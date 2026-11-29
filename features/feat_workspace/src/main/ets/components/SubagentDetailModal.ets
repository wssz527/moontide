import { JSON as ArkJson } from '@kit.ArkTS';
import { pasteboard } from '@kit.BasicServicesKit';
import {
  BreakpointState,
  FloatingSurfaceModifier,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  MaterialGate,
  MaterialTier,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  AgentCollapsePolicy,
  AgentTurnsPage,
  ConnectionHealthState,
  ConversationTurnState,
  DataSourceProvider,
  getWorkspaceFocusStore,
  IRemoteDataSource,
  RealtimeChannelReadiness,
  RemoteSessionSubscription,
  RemoteSourceSnapshot,
  TaskOutcome,
  TaskStatus,
  TaskState,
  TurnItemState,
  WorkspaceFocusStore,
  WsItemDeltaFrame,
  WsItemFrame,
  WsItemUpdatedFrame,
  WsServerFrame,
  WsTaskFrame,
  WsTaskListFrame,
  WsTurnsFrame
} from '@kimi/core_network';
import {
  describeChannelReadinessReason,
  matchesWsSourceHost,
  resolveToneColor,
  resolveToneSoftColor,
  taskOutcomeLabel,
  taskOutcomeTone,
  WorkspaceTone,
  WorkspaceWsBridge
} from './WorkspaceModels';

const MIN_MODAL_WIDTH: number = 300;
const MAX_MODAL_WIDTH: number = 640;
const MIN_SIDE_MARGIN: number = 12;
const MAX_SIDE_MARGIN: number = 72;
const MIN_MODAL_HEIGHT: number = 320;
const MAX_MODAL_HEIGHT: number = 720;
const HEADER_RESERVE_VP: number = 56;
const SUBAGENT_ANSI_RE: RegExp = /\x1B\[[0-9;?]*[ -/]*[@-~]|\x1B\][^\x07\x1B]*(?:\x07|\x1B\\)/g;

interface SubagentToolInputSummary {
  description?: string;
  command?: string;
  path?: string;
  file_path?: string;
  filePath?: string;
  pattern?: string;
  query?: string;
  url?: string;
}

function stripSubagentAnsi(text: string): string {
  return text.indexOf('\x1B') >= 0 ? text.replace(SUBAGENT_ANSI_RE, '') : text;
}

function resolveSubagentToolSummary(item: TurnItemState): string {
  if (item.inputText.trim().length > 0) {
    return stripSubagentAnsi(item.inputText).replace(/[\r\n\t]+/g, ' ').trim();
  }
  if (item.inputRawJson.trim().startsWith('{')) {
    try {
      const parsed: SubagentToolInputSummary = ArkJson.parse(item.inputRawJson) as SubagentToolInputSummary;
      const picked: string = parsed.description ?? parsed.path ?? parsed.file_path ?? parsed.filePath ??
        parsed.command ?? parsed.pattern ?? parsed.query ?? parsed.url ?? '';
      if (typeof picked === 'string' && picked.trim().length > 0) {
        return picked.replace(/[\r\n\t]+/g, ' ').trim();
      }
    } catch (_err) {
    }
  }
  return item.status === 'running' ? '执行中' : '';
}

@ObservedV2
class SubagentEntry {
  @Trace agentId: string = '';
  @Trace taskId: string = '';
  @Trace ownerAgentId: string = 'main';
  @Trace description: string = '';
  @Trace status: TaskStatus | '' = '';
  @Trace outcome?: TaskOutcome | 'interrupted';
  @Trace phase: string = '';
  @Trace detached: boolean = false;
  @Trace model: string = '';
  @Trace thinking: string = '';
  @Trace outputText: string = '';
  @Trace resultSummary: string = '';
}

function subagentStatusTone(entry: SubagentEntry | undefined): WorkspaceTone {
  return entry?.status === 'running' ? 'amber' : taskOutcomeTone(entry?.outcome);
}

function subagentChipTitle(entry: SubagentEntry): string {
  const raw: string = entry.description.trim();
  return raw.length > 16 ? `${raw.substring(0, 15)}…` : raw;
}

@ComponentV2
struct SubagentChip {
  @Require @Param entry: SubagentEntry;
  @Param selected: boolean = false;
  @Param isDark: boolean = false;
  @Param onSelect?: (agentId: string) => void = undefined;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: 6 }) {
      if (this.entry.status === 'running') {
        LoadingProgress()
          .width(9)
          .height(9)
          .color(this.palette().warningAmber)
      } else {
        Row()
          .width(6)
          .height(6)
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(resolveToneColor(subagentStatusTone(this.entry), this.palette()))
      }
      Text(subagentChipTitle(this.entry))
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.selected ? this.palette().textStrong : this.palette().textSecondary)
        .maxLines(1)
    }
    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
    .borderRadius(KimiRadiusScale.PILL)
    .backgroundColor(this.selected ? this.palette().selectionFill : this.palette().surfaceSubtle)
    .onClick(() => {
      if (this.onSelect !== undefined) {
        this.onSelect(this.entry.agentId);
      }
    })
  }
}

@ComponentV2
struct SubagentTimelineItem {
  @Require @Param item: TurnItemState;
  @Param collapsePolicy: AgentCollapsePolicy = 'auto';
  @Param isDark: boolean = false;
  @Param onCopyText?: (text: string) => boolean = undefined;
  @Param onQuoteText?: (text: string) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private expanded: boolean = true;
  @Local private copied: boolean = false;
  private manualOverride: boolean = false;
  private boundItemId: string = '';
  private copyTimerId: number = -1;
  private disposed: boolean = false;

  private isLongPrompt(): boolean {
    if (this.item.type !== 'user_message') {
      return false;
    }
    return this.item.text.length > 160 || this.item.text.indexOf('\n') >= 0;
  }

  aboutToAppear(): void {
    this.boundItemId = this.item.itemId;
    this.expanded = this.defaultExpanded();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearCopyTimer();
  }

  @Monitor('item')
  onItemSwapped(): void {
    if (this.item.itemId === this.boundItemId) {
      return;
    }
    this.boundItemId = this.item.itemId;
    this.manualOverride = false;
    this.clearCopyTimer();
    this.copied = false;
    this.expanded = this.defaultExpanded();
  }

  @Monitor('collapsePolicy')
  onPolicyChanged(): void {
    if (!this.manualOverride) {
      this.expanded = this.defaultExpanded();
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private defaultExpanded(): boolean {
    if (this.item.type === 'user_message') {
      return !this.isLongPrompt();
    }
    if (this.item.type === 'reasoning' || this.item.type === 'tool_call') {
      return this.collapsePolicy === 'always_expand';
    }
    return true;
  }

  private canToggle(): boolean {
    if (this.item.type === 'user_message') {
      return this.isLongPrompt();
    }
    if (this.item.type === 'reasoning') {
      return true;
    }
    if (this.item.type === 'tool_call') {
      return this.item.output.length > 0 || this.item.error.length > 0;
    }
    return false;
  }

  private toggleExpanded(): void {
    if (!this.canToggle()) {
      return;
    }
    this.manualOverride = true;
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.expanded = !this.expanded;
    });
  }

  private clearCopyTimer(): void {
    if (this.copyTimerId >= 0) {
      clearTimeout(this.copyTimerId);
      this.copyTimerId = -1;
    }
  }

  private copyText(text: string): void {
    if (text.length === 0) {
      return;
    }
    const ok: boolean = this.onCopyText !== undefined ? this.onCopyText(text) : false;
    if (!ok) {
      return;
    }
    this.clearCopyTimer();
    this.copied = true;
    this.copyTimerId = setTimeout(() => {
      if (!this.disposed) {
        this.copied = false;
      }
      this.copyTimerId = -1;
    }, 1500);
  }

  private toolStageLabel(): string {
    if (this.item.status === 'ended') {
      if (this.item.outcome === 'failed') {
        return '失败';
      }
      if (this.item.outcome === 'interrupted') {
        return '已中断';
      }
      return '完成';
    }
    return this.item.stage === 'awaiting_approval' ? '待审批' : '执行中';
  }

  private toolStageColor(): string {
    if (this.item.status === 'ended' && this.item.outcome === 'failed') {
      return this.palette().dangerRed;
    }
    if (this.item.status === 'running') {
      return this.palette().warningAmber;
    }
    return this.palette().textTertiary;
  }

  build() {
    if (this.item.type === 'user_message') {
      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Text('主代理委派')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textTertiary)
          Blank()
          if (this.isLongPrompt()) {
            Text(this.expanded ? '收起' : '展开指令')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().accentLink)
          }
        }
        .width('100%')
        .onClick(() => {
          this.toggleExpanded();
        })
        Text(this.item.text.length > 0 ? stripSubagentAnsi(this.item.text) : '（无任务指令）')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
          .lineHeight(scaleLineHeight(19, this.prefs.appFontScale))
          .maxLines(this.expanded ? undefined : 3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .copyOption(CopyOptions.LocalDevice)
          .width('100%')
          .onClick(() => {
            if (!this.expanded && this.isLongPrompt()) {
              this.toggleExpanded();
            }
          })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 8, bottom: 8 })
      .borderRadius(KimiRadius.SM)
      .backgroundColor(this.palette().surfaceSubtle)
      .border({ width: { left: 2 }, color: this.palette().borderStrong })
    } else if (this.item.type === 'reasoning') {
      Column({ space: 4 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(KimiTypography.MICRO)
            .fontColor([this.palette().textTertiary])
            .rotate({ angle: this.expanded ? 90 : 0 })
            .animation({ curve: MotionCurves.springMicro() })
          Text('思考过程')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textSecondary)
          Blank()
          Text(`${this.item.text.length} 字`)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
        }
        .width('100%')
        .onClick(() => {
          this.toggleExpanded();
        })

        if (this.expanded) {
          Text(this.item.text)
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .lineHeight(scaleLineHeight(19, this.prefs.appFontScale))
            .copyOption(CopyOptions.LocalDevice)
            .width('100%')
            .padding({ left: 16, top: 2 })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 10, right: 10, top: 7, bottom: 7 })
      .borderRadius(KimiRadius.SM)
      .backgroundColor(this.palette().surfaceSubtle)
    } else if (this.item.type === 'tool_call') {
      Column({ space: 6 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(KimiTypography.MICRO)
            .fontColor([this.item.output.length > 0 || this.item.error.length > 0
              ? this.palette().textTertiary
              : Color.Transparent])
            .rotate({ angle: this.expanded ? 90 : 0 })
            .animation({ curve: MotionCurves.springMicro() })
          Text(this.item.toolName.length > 0 ? this.item.toolName : 'Tool')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
          Text(resolveSubagentToolSummary(this.item))
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(this.toolStageLabel())
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.toolStageColor())
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.toggleExpanded();
        })

        if (this.expanded && this.item.output.length > 0) {
          Text(stripSubagentAnsi(this.item.output))
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontFamily('HarmonyOS Sans Mono')
            .fontColor(this.palette().textSecondary)
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .copyOption(CopyOptions.LocalDevice)
            .width('100%')
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(KimiRadius.XS)
            .backgroundColor(this.palette().surfaceSubtle)
        }

        if (this.expanded && this.item.error.length > 0) {
          Text(stripSubagentAnsi(this.item.error))
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().dangerRed)
            .width('100%')
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(KimiRadius.XS)
            .backgroundColor(this.palette().dangerRedSoft)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    } else if (this.item.type === 'assistant_message') {
      Column({ space: 6 }) {
        Text('子代理结论')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textTertiary)
        Text(this.item.text.length > 0 ? stripSubagentAnsi(this.item.text) : '（暂无正文输出）')
          .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
          .lineHeight(scaleLineHeight(21, this.prefs.appFontScale))
          .copyOption(CopyOptions.LocalDevice)
          .width('100%')
        if (this.item.text.trim().length > 0) {
          Row({ space: KimiSpacing.XS }) {
            Text('引用到主对话')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().accentLink)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(KimiRadius.PILL)
              .backgroundColor(this.palette().surfaceSubtle)
              .onClick(() => {
                if (this.onQuoteText !== undefined) {
                  this.onQuoteText(this.item.text);
                }
              })

            Text(this.copied ? '已复制' : '复制')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.copied
                ? this.palette().successGreen
                : this.palette().textSecondary)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(KimiRadius.PILL)
              .backgroundColor(this.palette().surfaceSubtle)
              .onClick(() => {
                this.copyText(this.item.text);
              })
          }
          .width('100%')
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ top: 4 })
    } else if (this.item.text.length > 0) {
      Text(this.item.text)
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)
        .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
        .width('100%')
    }
  }
}

@ComponentV2
export struct SubagentDetailModal {
  @Param onClose?: () => void = undefined;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private currentAgentId: string = '';
  @Local private subagents: SubagentEntry[] = [];
  @Local private items: TurnItemState[] = [];
  @Local private loading: boolean = false;
  @Local private errorText: string = '';
  @Local private actionBusy: 'stop' | 'background' | '' = '';
  @Local private armedStopTaskId: string = '';
  @Local private actionNotice: string = '';
  @Local private availableHeightVp: number = 0;
  @Local private channelCanWrite: boolean = true;
  @Local private channelBlockReason: string = '';

  private readonly scroller: Scroller = new Scroller();
  private readonly listScroller: ListScroller = new ListScroller();
  private pendingScrollToLatest: boolean = false;
  private scrollLatestTimer: number = -1;
  private subscribedAgentId: string = '';
  private subscription?: RemoteSessionSubscription;
  private snapshot?: RemoteSourceSnapshot;
  private wsListener: WorkspaceWsBridge | undefined = undefined;
  private disposed: boolean = false;
  private loadSeq: number = 0;

  aboutToAppear(): void {
    this.disposed = false;
    this.bindSource();
    this.currentAgentId = this.focus.activeSubagentId;
    void this.loadAll(this.currentAgentId);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.loadSeq += 1;
    if (this.scrollLatestTimer >= 0) {
      clearTimeout(this.scrollLatestTimer);
      this.scrollLatestTimer = -1;
    }
    this.detachWsListener();
    this.releaseSubscription();
    this.snapshot = undefined;
  }

  @Monitor('focus.activeSubagentId')
  onRequestedSubagentChanged(): void {
    const requested: string = this.focus.activeSubagentId;
    if (requested.length === 0 || requested === this.currentAgentId) {
      return;
    }
    this.switchAgent(requested);
  }

  @Monitor('focus.activeSessionId', 'focus.activeDeviceId', 'focus.activeHostId',
    'focus.activeDataSourceMode', 'focus.remoteFocusRevision')
  onSessionChanged(): void {
    this.loadSeq += 1;
    this.detachWsListener();
    this.releaseSubscription();
    this.applyItemList([]);
    this.applySubagentList([]);
    this.errorText = '';
    this.actionNotice = '';
    this.armedStopTaskId = '';
    this.actionBusy = '';
    this.loading = false;
    this.bindSource();
    this.currentAgentId = this.focus.activeSubagentId;
    if (this.currentAgentId.length > 0) {
      void this.loadAll(this.currentAgentId);
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private materialTier(): MaterialTier {
    return MaterialGate.parseTier(this.focus.materialTier);
  }

  @Monitor('focus.realtimeChannelRevision')
  onRealtimeChannelChanged(): void {
    this.refreshChannelReadiness();
  }

  private refreshChannelReadiness(): void {
    const snapshot: RemoteSourceSnapshot | undefined = this.snapshot;
    if (snapshot === undefined || snapshot.deviceId.length === 0) {
      this.channelCanWrite = true;
      this.channelBlockReason = '';
      return;
    }
    const readiness: RealtimeChannelReadiness = snapshot.source.getRealtimeChannelReadiness(
      snapshot.deviceId,
      snapshot.hostId
    );
    this.channelCanWrite = readiness.canWrite;
    this.channelBlockReason = describeChannelReadinessReason(readiness);
    if (!this.channelCanWrite) {
      this.armedStopTaskId = '';
    }
  }

  private bindSource(): void {
    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    this.snapshot = snapshot;
    this.refreshChannelReadiness();
    if (snapshot.sessionId.length > 0) {
      this.attachWsListener(snapshot.source);
    }
  }

  private dismiss(restoreWorkspaceSheet: boolean = true): void {
    if (!restoreWorkspaceSheet) {
      this.focus.closeSubagentModal(false);
      return;
    }
    if (this.onClose !== undefined) {
      this.onClose();
      return;
    }
    this.focus.closeSubagentModal(true);
  }

  private attachWsListener(ds: IRemoteDataSource): void {
    this.detachWsListener();
    const bridge: WorkspaceWsBridge = new WorkspaceWsBridge((frame: WsServerFrame, sourceHostId?: string): void => {
      this.handleWsFrame(frame, sourceHostId);
    }, (sourceHostId?: string): void => {
      const snapshot: RemoteSourceSnapshot | undefined = this.snapshot;
      if (snapshot !== undefined && matchesWsSourceHost(sourceHostId, snapshot.hostId)) {
        this.refreshChannelReadiness();
      }
    });
    this.wsListener = bridge;
    ds.addWsListener(bridge);
  }

  private detachWsListener(): void {
    if (this.snapshot !== undefined && this.wsListener !== undefined) {
      this.snapshot.source.removeWsListener(this.wsListener);
    }
    this.wsListener = undefined;
  }

  private releaseSubscription(): void {
    const handle: RemoteSessionSubscription | undefined = this.subscription;
    this.subscription = undefined;
    this.subscribedAgentId = '';
    if (handle !== undefined) {
      void handle.release().catch(() => undefined);
    }
  }

  private isCurrentSource(snapshot: RemoteSourceSnapshot): boolean {
    return !this.disposed && snapshot === this.snapshot && DataSourceProvider.isRemoteSourceCurrent(snapshot);
  }

  private isStale(seq: number, snapshot: RemoteSourceSnapshot, agentId: string): boolean {
    return seq !== this.loadSeq || agentId !== this.currentAgentId || !this.isCurrentSource(snapshot);
  }

  private applyItemList(next: TurnItemState[]): void {
    const wasEmpty: boolean = this.items.length === 0;
    this.items = next;
    if ((wasEmpty || this.pendingScrollToLatest) && next.length > 1) {
      this.pendingScrollToLatest = false;
      this.scheduleScrollToLatest();
    }
  }

  private scheduleScrollToLatest(): void {
    if (this.scrollLatestTimer >= 0) {
      clearTimeout(this.scrollLatestTimer);
    }
    this.scrollLatestTimer = setTimeout(() => {
      this.scrollLatestTimer = -1;
      if (!this.disposed && this.items.length > 1) {
        try {
          this.listScroller.scrollToIndex(this.items.length - 1, false, ScrollAlign.END);
        } catch (_err) {
        }
      }
    }, 60);
  }

  private applySubagentList(next: SubagentEntry[]): void {
    const merged: SubagentEntry[] = [];
    for (let i = 0; i < next.length; i++) {
      const incoming: SubagentEntry = next[i];
      const existing: SubagentEntry | undefined = this.entryOf(this.subagents, incoming.agentId);
      if (existing !== undefined) {
        this.copyEntry(existing, incoming);
        merged.push(existing);
      } else {
        merged.push(incoming);
      }
    }
    this.subagents = merged;
  }

  private entryOf(list: SubagentEntry[], agentId: string): SubagentEntry | undefined {
    for (let i = 0; i < list.length; i++) {
      if (list[i].agentId === agentId) {
        return list[i];
      }
    }
    return undefined;
  }

  private copyEntry(target: SubagentEntry, src: SubagentEntry): void {
    target.taskId = src.taskId;
    target.ownerAgentId = src.ownerAgentId;
    target.description = src.description;
    target.status = src.status;
    target.outcome = src.outcome;
    target.phase = src.phase;
    target.detached = src.detached;
    target.model = src.model;
    target.thinking = src.thinking;
    target.outputText = src.outputText;
    target.resultSummary = src.resultSummary;
  }

  private fillEntryFromTask(entry: SubagentEntry, task: TaskState): void {
    entry.agentId = task.childAgentId;
    entry.taskId = task.taskId;
    entry.ownerAgentId = task.agentId.length > 0 ? task.agentId : 'main';
    entry.description = task.description.length > 0 ? task.description : task.childAgentId;
    entry.status = task.status;
    entry.outcome = task.outcome;
    entry.phase = task.phase ?? '';
    entry.detached = task.detached;
    entry.model = task.model ?? '';
    entry.thinking = task.thinking ?? '';
    entry.outputText = task.outputText;
    entry.resultSummary = task.resultSummary ?? '';
  }

  private buildSubagentEntries(tasks: TaskState[], targetAgentId: string): SubagentEntry[] {
    const entries: SubagentEntry[] = [];
    const indexByAgent: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < tasks.length; i++) {
      const task: TaskState = tasks[i];
      if (task.kind !== 'subagent' || task.childAgentId.length === 0) {
        continue;
      }
      const existingIdx: number | undefined = indexByAgent.get(task.childAgentId);
      const entry: SubagentEntry = new SubagentEntry();
      this.fillEntryFromTask(entry, task);
      if (existingIdx !== undefined) {
        if (entries[existingIdx].status === 'running' && entry.status !== 'running') {
          continue;
        }
        entries[existingIdx] = entry;
      } else {
        indexByAgent.set(task.childAgentId, entries.length);
        entries.push(entry);
      }
    }
    const matched: boolean = entries.some((entry: SubagentEntry): boolean => entry.agentId === targetAgentId);
    if (!matched && targetAgentId.length > 0) {
      const fallback: SubagentEntry = new SubagentEntry();
      fallback.agentId = targetAgentId;
      fallback.taskId = this.focus.activeSubagentTaskId;
      fallback.description = this.focus.activeSubagentTitle.length > 0
        ? this.focus.activeSubagentTitle
        : targetAgentId;
      entries.unshift(fallback);
    }
    entries.sort((left: SubagentEntry, right: SubagentEntry): number => {
      const leftRunning: boolean = left.status === 'running';
      const rightRunning: boolean = right.status === 'running';
      if (leftRunning !== rightRunning) {
        return leftRunning ? -1 : 1;
      }
      return 0;
    });
    return entries;
  }

  private currentEntry(): SubagentEntry | undefined {
    for (let i = 0; i < this.subagents.length; i++) {
      if (this.subagents[i].agentId === this.currentAgentId) {
        return this.subagents[i];
      }
    }
    return this.subagents.length > 0 ? this.subagents[0] : undefined;
  }

  private switchAgent(agentId: string): void {
    if (agentId.length === 0 || agentId === this.currentAgentId) {
      return;
    }
    this.releaseSubscription();
    this.currentAgentId = agentId;
    this.pendingScrollToLatest = true;
    this.applyItemList([]);
    this.errorText = '';
    this.actionNotice = '';
    this.armedStopTaskId = '';
    this.subagents = this.subagents.slice();
    void this.loadAgentTurns(agentId);
  }

  private async loadAll(agentId: string): Promise<void> {
    const snapshot: RemoteSourceSnapshot | undefined = this.snapshot;
    if (snapshot === undefined || snapshot.sessionId.length === 0 || !this.isCurrentSource(snapshot)) {
      return;
    }
    const seq: number = ++this.loadSeq;
    this.loading = true;
    this.errorText = '';
    try {
      const tasks: TaskState[] = await snapshot.source.listSessionTasks(snapshot.sessionId, 'main', snapshot.hostId);
      if (seq !== this.loadSeq || !this.isCurrentSource(snapshot)) {
        return;
      }
      const nextEntries: SubagentEntry[] = this.buildSubagentEntries(tasks, agentId);
      this.applySubagentList(nextEntries);
      const resolvedId: string = agentId || (nextEntries.length > 0 ? nextEntries[0].agentId : '');
      this.currentAgentId = resolvedId;
      if (resolvedId.length === 0) {
        this.loading = false;
        return;
      }
      await this.subscribeAndFetch(seq, snapshot, resolvedId);
    } catch (_err) {
      if (seq !== this.loadSeq || !this.isCurrentSource(snapshot)) {
        return;
      }
      this.loading = false;
      this.errorText = snapshot.source.getConnectionHealth() === ConnectionHealthState.HOST_SLEEPING
        ? '电脑休眠中，唤醒后可重新拉取子代理轨迹'
        : '拉取子代理信息失败，请重试';
    }
  }

  private async loadAgentTurns(agentId: string): Promise<void> {
    const snapshot: RemoteSourceSnapshot | undefined = this.snapshot;
    if (snapshot === undefined || snapshot.sessionId.length === 0 || !this.isCurrentSource(snapshot)) {
      return;
    }
    const seq: number = ++this.loadSeq;
    this.loading = true;
    this.errorText = '';
    try {
      await this.subscribeAndFetch(seq, snapshot, agentId);
    } catch (_err) {
      if (this.isStale(seq, snapshot, agentId)) {
        return;
      }
      this.loading = false;
      this.errorText = snapshot.source.getConnectionHealth() === ConnectionHealthState.HOST_SLEEPING
        ? '电脑休眠中，唤醒后可重新拉取子代理轨迹'
        : '拉取子代理轨迹失败，请重试';
    }
  }

  private async subscribeAndFetch(seq: number, snapshot: RemoteSourceSnapshot, agentId: string): Promise<void> {
    if (this.subscribedAgentId !== agentId) {
      this.releaseSubscription();
      const handle: RemoteSessionSubscription = await DataSourceProvider.retainSessionSubscription(snapshot, [agentId]);
      if (this.isStale(seq, snapshot, agentId)) {
        void handle.release().catch(() => undefined);
        return;
      }
      this.subscription = handle;
      this.subscribedAgentId = agentId;
    }
    const page: AgentTurnsPage = await snapshot.source.listAgentTurns(snapshot.sessionId, agentId,
      undefined, undefined, snapshot.hostId);
    if (this.isStale(seq, snapshot, agentId)) {
      return;
    }
    this.applyTurns(page.turns);
    this.loading = false;
  }

  private handleWsFrame(frame: WsServerFrame, sourceHostId?: string): void {
    const snapshot: RemoteSourceSnapshot | undefined = this.snapshot;
    if (snapshot === undefined || !this.isCurrentSource(snapshot) ||
      !matchesWsSourceHost(sourceHostId, snapshot.hostId)) {
      return;
    }
    const sid: string = snapshot.sessionId;
    if (frame.type === 'task.list') {
      const listFrame: WsTaskListFrame = frame as WsTaskListFrame;
      if (listFrame.sessionId === sid && (listFrame.agentId === 'main' || listFrame.agentId.length === 0)) {
        this.applySubagentList(this.buildSubagentEntries(listFrame.tasks, this.currentAgentId));
      }
      return;
    }
    if (frame.type === 'task') {
      const taskFrame: WsTaskFrame = frame as WsTaskFrame;
      if (taskFrame.sessionId === sid && taskFrame.task.kind === 'subagent') {
        this.upsertTaskEntry(taskFrame.task);
      }
      return;
    }
    if (this.currentAgentId.length === 0) {
      return;
    }
    if (frame.type === 'turns') {
      const turnsFrame: WsTurnsFrame = frame as WsTurnsFrame;
      if (turnsFrame.sessionId === sid && turnsFrame.agentId === this.currentAgentId) {
        this.applyTurns(turnsFrame.turns);
        this.loading = false;
      }
      return;
    }
    if (frame.type === 'item.started' || frame.type === 'item.ended') {
      const itemFrame: WsItemFrame = frame as WsItemFrame;
      if (itemFrame.sessionId === sid && itemFrame.agentId === this.currentAgentId) {
        this.upsertItem(itemFrame.item);
      }
      return;
    }
    if (frame.type === 'item.updated') {
      const updatedFrame: WsItemUpdatedFrame = frame as WsItemUpdatedFrame;
      if (updatedFrame.sessionId === sid && updatedFrame.agentId === this.currentAgentId) {
        this.patchItem(updatedFrame);
      }
      return;
    }
    if (frame.type === 'item.delta') {
      const deltaFrame: WsItemDeltaFrame = frame as WsItemDeltaFrame;
      if (deltaFrame.sessionId === sid && deltaFrame.agentId === this.currentAgentId) {
        this.appendDelta(deltaFrame);
      }
    }
  }

  private upsertTaskEntry(task: TaskState): void {
    if (task.childAgentId.length === 0) {
      return;
    }
    const next: SubagentEntry[] = [];
    let replaced: boolean = false;
    for (let i = 0; i < this.subagents.length; i++) {
      const cur: SubagentEntry = this.subagents[i];
      if (cur.agentId === task.childAgentId) {
        this.fillEntryFromTask(cur, task);
        next.push(cur);
        replaced = true;
      } else {
        next.push(cur);
      }
    }
    if (!replaced) {
      const entry: SubagentEntry = new SubagentEntry();
      this.fillEntryFromTask(entry, task);
      next.push(entry);
    }
    this.subagents = next;
  }

  private cloneItem(src: TurnItemState): TurnItemState {
    const copy: TurnItemState = new TurnItemState();
    copy.itemId = src.itemId;
    copy.type = src.type;
    copy.status = src.status;
    copy.outcome = src.outcome;
    copy.createdAt = src.createdAt;
    copy.text = src.text;
    copy.toolName = src.toolName;
    copy.stage = src.stage;
    copy.inputText = src.inputText;
    copy.inputRawJson = src.inputRawJson;
    copy.output = src.output;
    copy.error = src.error;
    copy.note = src.note;
    copy.taskId = src.taskId;
    return copy;
  }

  private applyTurns(turns: ConversationTurnState[]): void {
    const collected: TurnItemState[] = [];
    for (let i = 0; i < turns.length; i++) {
      const turnItems: TurnItemState[] = turns[i].items;
      for (let j = 0; j < turnItems.length; j++) {
        const src: TurnItemState = turnItems[j];
        const existing: TurnItemState | undefined = this.itemOf(src.itemId);
        if (existing !== undefined) {
          this.copyInto(existing, src);
          collected.push(existing);
        } else {
          collected.push(this.cloneItem(src));
        }
      }
    }
    this.applyItemList(collected);
  }

  private itemOf(itemId: string): TurnItemState | undefined {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].itemId === itemId) {
        return this.items[i];
      }
    }
    return undefined;
  }

  private copyInto(target: TurnItemState, src: TurnItemState): void {
    target.type = src.type;
    target.status = src.status;
    target.outcome = src.outcome;
    target.createdAt = src.createdAt;
    target.text = src.text;
    target.toolName = src.toolName;
    target.stage = src.stage;
    target.inputText = src.inputText;
    target.inputRawJson = src.inputRawJson;
    target.output = src.output;
    target.error = src.error;
    target.note = src.note;
    target.taskId = src.taskId;
  }

  // 流式增量与字段补丁只原地写 @Trace 字段，让可见项按属性刷新，避免每个 delta 整表 reload。
  private upsertItem(item: TurnItemState): void {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].itemId === item.itemId) {
        this.copyInto(this.items[i], item);
        return;
      }
    }
    this.applyItemList(this.items.concat([this.cloneItem(item)]));
  }

  private patchItem(frame: WsItemUpdatedFrame): void {
    for (let i = 0; i < this.items.length; i++) {
      const cur: TurnItemState = this.items[i];
      if (cur.itemId !== frame.itemId) {
        continue;
      }
      if (frame.set.status !== undefined) {
        cur.status = frame.set.status;
      }
      if (frame.set.outcome !== undefined) {
        cur.outcome = frame.set.outcome;
      }
      if (frame.set.toolName !== undefined) {
        cur.toolName = frame.set.toolName;
      }
      if (frame.set.stage !== undefined) {
        cur.stage = frame.set.stage;
      }
      if (frame.set.inputText !== undefined) {
        cur.inputText = frame.set.inputText;
      }
      if (frame.set.output !== undefined) {
        cur.output = frame.set.output;
      }
      if (frame.set.error !== undefined) {
        cur.error = frame.set.error;
      }
      if (frame.set.note !== undefined) {
        cur.note = frame.set.note;
      }
      return;
    }
  }

  private appendDelta(frame: WsItemDeltaFrame): void {
    for (let i = 0; i < this.items.length; i++) {
      const cur: TurnItemState = this.items[i];
      if (cur.itemId !== frame.itemId) {
        continue;
      }
      if (frame.field === 'text') {
        cur.text = `${cur.text}${frame.delta}`;
      } else if (frame.field === 'input_text') {
        cur.inputText = `${cur.inputText}${frame.delta}`;
      } else {
        cur.output = `${cur.output}${frame.delta}`;
      }
      return;
    }
  }

  private async stopCurrentSubagent(): Promise<void> {
    if (!this.channelCanWrite) {
      this.actionNotice = this.channelBlockReason.length > 0
        ? this.channelBlockReason
        : '当前主机实时通道未就绪，暂不可停止子代理。';
      return;
    }
    const entry: SubagentEntry | undefined = this.currentEntry();
    if (entry === undefined || entry.taskId.length === 0 || entry.status !== 'running' || this.actionBusy.length > 0) {
      return;
    }
    const snapshot: RemoteSourceSnapshot | undefined = this.snapshot;
    if (snapshot === undefined || !this.isCurrentSource(snapshot)) {
      return;
    }
    if (this.armedStopTaskId !== entry.taskId) {
      this.armedStopTaskId = entry.taskId;
      this.actionNotice = '点按「确认停止」将终止该子代理。';
      return;
    }
    this.armedStopTaskId = '';
    this.actionBusy = 'stop';
    this.actionNotice = '';
    try {
      const task: TaskState = await snapshot.source.stopTask(snapshot.sessionId, entry.ownerAgentId,
        entry.taskId, snapshot.hostId);
      if (this.isCurrentSource(snapshot)) {
        entry.status = task.status;
        entry.outcome = task.outcome;
        if (entry.agentId === this.currentAgentId) {
          this.actionNotice = '已发送停止指令';
        }
      }
    } catch (_err) {
      if (this.isCurrentSource(snapshot)) {
        this.actionNotice = '停止子代理失败，请重试';
      }
    } finally {
      if (this.isCurrentSource(snapshot)) {
        this.actionBusy = '';
      }
    }
  }

  private async backgroundCurrentSubagent(): Promise<void> {
    if (!this.channelCanWrite) {
      this.actionNotice = this.channelBlockReason.length > 0
        ? this.channelBlockReason
        : '当前主机实时通道未就绪，暂不可转后台。';
      return;
    }
    const entry: SubagentEntry | undefined = this.currentEntry();
    if (entry === undefined || entry.taskId.length === 0 || entry.status !== 'running' ||
      entry.detached || this.actionBusy.length > 0) {
      return;
    }
    const snapshot: RemoteSourceSnapshot | undefined = this.snapshot;
    if (snapshot === undefined || !this.isCurrentSource(snapshot)) {
      return;
    }
    this.armedStopTaskId = '';
    this.actionBusy = 'background';
    this.actionNotice = '';
    try {
      const task: TaskState = await snapshot.source.backgroundTask(snapshot.sessionId, entry.ownerAgentId,
        entry.taskId, snapshot.hostId);
      if (this.isCurrentSource(snapshot)) {
        entry.detached = task.detached;
        if (entry.agentId === this.currentAgentId) {
          this.actionNotice = '已转入后台运行';
        }
      }
    } catch (_err) {
      if (this.isCurrentSource(snapshot)) {
        this.actionNotice = '该子代理暂不支持转后台';
      }
    } finally {
      if (this.isCurrentSource(snapshot)) {
        this.actionBusy = '';
      }
    }
  }

  private writeClipboard(text: string): boolean {
    if (text.length === 0) {
      return false;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setDataSync(data);
      return true;
    } catch (_err) {
      return false;
    }
  }

  private quoteToMainChat(text: string): void {
    const trimmed: string = text.trim();
    if (trimmed.length === 0) {
      return;
    }
    const entry: SubagentEntry | undefined = this.currentEntry();
    const source: string = entry !== undefined && entry.description.length > 0
      ? `子代理 · ${entry.description}`
      : `子代理 · ${this.currentAgentId}`;
    this.focus.quoteTextToChat(trimmed, source);
  }

  private statusLabel(entry: SubagentEntry | undefined): string {
    if (entry === undefined) {
      return '只读';
    }
    if (entry.status === 'running') {
      return entry.phase === 'suspended' ? '挂起' : '运行中';
    }
    return entry.status === '' ? '状态待同步' : taskOutcomeLabel(entry.outcome);
  }

  private statusColor(entry: SubagentEntry | undefined): string {
    return resolveToneColor(subagentStatusTone(entry), this.palette());
  }

  private statusSoftBg(entry: SubagentEntry | undefined): string {
    return resolveToneSoftColor(subagentStatusTone(entry), this.palette());
  }

  private modalWidth(): number {
    const rawMargin: number = this.bp.widthVp >= 840 ? MAX_SIDE_MARGIN : MIN_SIDE_MARGIN;
    const candidate: number = this.bp.widthVp - rawMargin * 2;
    return Math.max(MIN_MODAL_WIDTH, Math.min(MAX_MODAL_WIDTH, candidate));
  }

  private modalHeight(): number {
    const measured: number = this.availableHeightVp > 0 ? this.availableHeightVp : this.bp.heightVp;
    const available: number = measured - this.bp.topSafeAreaVp - this.bp.bottomSafeAreaVp - HEADER_RESERVE_VP;
    if (available >= MAX_MODAL_HEIGHT) {
      return MAX_MODAL_HEIGHT;
    }
    return Math.max(MIN_MODAL_HEIGHT, available);
  }

  private onStageResize(height: Length): void {
    const measured: number = typeof height === 'number' ? height : 0;
    if (measured > 0 && Math.abs(measured - this.availableHeightVp) >= 1) {
      this.availableHeightVp = measured;
    }
  }

  private metaLine(entry: SubagentEntry | undefined): string {
    if (entry === undefined) {
      return this.currentAgentId;
    }
    const parts: string[] = [];
    if (entry.model.length > 0) {
      parts.push(entry.model);
    }
    if (entry.thinking.length > 0) {
      parts.push(`思考 ${entry.thinking}`);
    }
    if (entry.agentId.length > 0) {
      parts.push(entry.agentId);
    }
    return parts.join(' · ');
  }
  private headerTitleText(): string {
    const total: number = this.subagents.length;
    if (total <= 1) {
      return '子代理详情';
    }
    let running: number = 0;
    for (let i: number = 0; i < total; i++) {
      if (this.subagents[i].status === 'running') {
        running += 1;
      }
    }
    if (running > 0) {
      return `子代理 · ${running} 运行中 / 共 ${total}`;
    }
    return `子代理 · 共 ${total} 个`;
  }

  @Builder
  private renderHeader(): void {
    Column({ space: 4 }) {
      Row({ space: KimiSpacing.XS }) {
        Row({ space: 4 }) {
          if (this.currentEntry()?.status === 'running') {
            LoadingProgress()
              .width(10)
              .height(10)
              .color(this.palette().warningAmber)
          }
          Text(this.statusLabel(this.currentEntry()))
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.statusColor(this.currentEntry()))
        }
        .padding({ left: 7, right: 7, top: 2, bottom: 2 })
        .borderRadius(KimiRadius.PILL)
        .backgroundColor(this.statusSoftBg(this.currentEntry()))

        Text(this.headerTitleText())
          .fontSize(scaleChromeFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
          .fontWeight(600)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([this.palette().textSecondary])
        }
        .width(32)
        .height(32)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(KimiRadiusScale.PILL)
        .backgroundColor(this.palette().surfaceSubtle)
        .accessibilityText('关闭子代理详情')
        .onClick(() => {
          this.dismiss(true);
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.currentEntry()?.description ?? (this.focus.activeSubagentTitle.length > 0
        ? this.focus.activeSubagentTitle
        : this.currentAgentId))
        .fontSize(scaleFontSize(13, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(19, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().textPrimary)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Text(this.metaLine(this.currentEntry()))
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontFamily('HarmonyOS Sans Mono')
        .fontColor(this.palette().textTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      if (this.currentEntry()?.status === 'running' && (this.currentEntry()?.taskId.length ?? 0) > 0) {
        Row({ space: KimiSpacing.XS }) {
          Text(this.actionBusy === 'stop' ? '停止中…' : (this.armedStopTaskId.length > 0 ? '确认停止' : '停止'))
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().dangerRed)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(this.palette().dangerRedSoft)
            .enabled(this.channelCanWrite && (this.actionBusy.length === 0 || this.actionBusy === 'stop'))
            .opacity(!this.channelCanWrite || (this.actionBusy.length > 0 && this.actionBusy !== 'stop') ? 0.45 : 1)
            .onClick(() => {
              void this.stopCurrentSubagent();
            })

          if (!(this.currentEntry()?.detached ?? false)) {
            Text(this.actionBusy === 'background' ? '转后台中…' : '转后台')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().textSecondary)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(KimiRadius.PILL)
              .backgroundColor(this.palette().surfaceSubtle)
              .enabled(this.channelCanWrite && this.actionBusy.length === 0)
              .opacity(!this.channelCanWrite || this.actionBusy.length > 0 ? 0.45 : 1)
              .onClick(() => {
                void this.backgroundCurrentSubagent();
              })
          }

          if (this.actionNotice.length > 0 || (!this.channelCanWrite && this.channelBlockReason.length > 0)) {
            Text(this.actionNotice.length > 0 ? this.actionNotice : this.channelBlockReason)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.armedStopTaskId.length > 0 ? this.palette().dangerRed : this.palette().textTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
        }
        .width('100%')
        .padding({ top: 2 })
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({
      left: KimiSpacing.LG,
      right: KimiSpacing.MD,
      top: KimiSpacing.MD,
      bottom: KimiSpacing.XS
    })
  }

  @Builder
  private renderSubagentSwitcher(): void {
    List({ space: KimiSpacing.XS }) {
      Repeat(this.subagents)
        .each((repeatItem: RepeatItem<SubagentEntry>) => {
          ListItem() {
            SubagentChip({
              entry: repeatItem.item,
              selected: repeatItem.item.agentId === this.currentAgentId,
              isDark: this.focus.isDarkTheme(),
              onSelect: (agentId: string): void => {
                this.switchAgent(agentId);
              }
            })
          }
        })
        .key((entry: SubagentEntry) => entry.agentId)
    }
    .listDirection(Axis.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .height(40)
    .padding({ left: KimiSpacing.LG, right: KimiSpacing.LG, top: 2, bottom: KimiSpacing.XS })
  }

  @Builder
  private renderFallbackState(): void {
    if (this.loading) {
      Column({ space: KimiSpacing.SM }) {
        LoadingProgress()
          .width(24)
          .height(24)
          .color(this.palette().textSecondary)
        Text('正在读取子代理执行过程…')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    } else if ((this.currentEntry()?.resultSummary.length ?? 0) > 0 ||
      (this.currentEntry()?.outputText.length ?? 0) > 0) {
      Scroll(this.scroller) {
        Column({ space: KimiSpacing.XS }) {
          Text((this.currentEntry()?.resultSummary.length ?? 0) > 0 ? '子代理结果摘要' : '实时任务输出')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textTertiary)
          Text(stripSubagentAnsi(
            (this.currentEntry()?.resultSummary.length ?? 0) > 0
              ? (this.currentEntry()?.resultSummary ?? '')
              : (this.currentEntry()?.outputText ?? '')
          ))
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontFamily('HarmonyOS Sans Mono')
            .fontColor(this.palette().textSecondary)
            .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
            .copyOption(CopyOptions.LocalDevice)
            .width('100%')
            .padding(KimiSpacing.SM)
            .borderRadius(KimiRadius.SM)
            .backgroundColor(this.palette().surfaceSubtle)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: KimiSpacing.LG, right: KimiSpacing.LG, top: KimiSpacing.XS, bottom: KimiSpacing.LG })
      }
      .scrollBar(BarState.Off)
      .width('100%')
      .layoutWeight(1)
    } else {
      Column({ space: KimiSpacing.XS }) {
        Text('暂无子代理执行记录')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textSecondary)
        Text('子代理产生思考、工具调用或阶段结论后，会在此实时更新。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .textAlign(TextAlign.Center)
          .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .padding(KimiSpacing.LG)
    }
  }

  @Builder
  private renderModalBody(): void {
    Column({ space: 0 }) {
      this.renderHeader()

      if (this.subagents.length >= 2) {
        this.renderSubagentSwitcher()
      }

      Divider()
        .strokeWidth(0.5)
        .color(this.palette().borderHairline)

      if (this.errorText.length > 0) {
        Row({ space: KimiSpacing.XS }) {
          Text(this.errorText)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().dangerRed)
            .layoutWeight(1)
          Text('重试')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accentLink)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(KimiRadiusScale.PILL)
            .backgroundColor(this.palette().surfaceSubtle)
            .onClick(() => {
              void this.loadAll(this.currentAgentId);
            })
        }
        .width('100%')
        .padding({ left: KimiSpacing.LG, right: KimiSpacing.MD, top: KimiSpacing.XS, bottom: KimiSpacing.XS })
        .alignItems(VerticalAlign.Center)
      }

      if (this.items.length === 0) {
        this.renderFallbackState()
      } else {
        List({ space: KimiSpacing.SM, scroller: this.listScroller }) {
          Repeat(this.items)
            .each((repeatItem: RepeatItem<TurnItemState>) => {
              ListItem() {
                SubagentTimelineItem({
                  item: repeatItem.item,
                  collapsePolicy: this.focus.agentCollapsePolicy,
                  isDark: this.focus.isDarkTheme(),
                  onCopyText: (text: string): boolean => this.writeClipboard(text),
                  onQuoteText: (text: string): void => {
                    this.quoteToMainChat(text);
                  }
                })
              }
            })
            .key((item: TurnItemState) => item.itemId)
        }
        .scrollBar(BarState.Off)
        .cachedCount(6)
        .edgeEffect(EdgeEffect.Spring)
        .width('100%')
        .layoutWeight(1)
        .padding({ left: KimiSpacing.LG, right: KimiSpacing.LG, top: KimiSpacing.SM, bottom: KimiSpacing.LG })
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.palette().scrimOverlay)
        .onClick(() => {
          this.dismiss(true);
        })

      Column() {
        this.renderModalBody()
      }
      .width(this.modalWidth())
      .height(this.modalHeight())
      .attributeModifier(new FloatingSurfaceModifier(
        this.materialTier(),
        this.focus.isDarkTheme(),
        KimiRadius.MODAL,
        true
      ))
      .clip(true)
      .onClick(() => {
      })
    }
    .width('100%')
    .height('100%')
    .onAreaChange((_oldValue: Area, newValue: Area) => {
      this.onStageResize(newValue.height);
    })
  }
}
