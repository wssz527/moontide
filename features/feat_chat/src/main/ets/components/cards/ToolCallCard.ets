import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiTypography,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { ToolCallAgentRef, WorkspaceFocusStore } from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { InteractionEndedHandler } from '../../models/ChatInteractionModels';
import { ChatRowModel, ChatSubagentSummary, shortSubagentModel } from '../../models/ChatRowModels';
import {
  ToolAgentCallDetail,
  ToolSkillCallDetail,
  ToolTodoEntry,
  ToolTodoStatus
} from '../../models/ChatToolPresentation';
import { ChatContextImageItem } from '../../models/ChatContextImages';
import { stripAnsiCodes } from '../../models/ChatTextSegments';
import { ContextImageGrid } from './ContextImageThumbnail';
import { PlanReviewCard } from './PlanReviewCard';
import { RichSelectablePlainText } from './RichMarkdownContent';
import { SelectionActionKind, selectionActionNotice } from './SelectionActions';
import { SmartUiHost } from './SmartUiHost';

const MONO_FONT: string = 'HarmonyOS Sans Mono';

// Every tool result stays on its summary line until the reader opens it: the log of a finished
// command is reference material, not the answer. A failure is reported in the summary row itself
// (red status label), so a collapsed row never hides that something went wrong.
@ComponentV2
export struct ToolCallCard {
  @Param row: ChatRowModel = new ChatRowModel();
  @Param isDark: boolean = false;
  @Require @Param focus: WorkspaceFocusStore;
  @Param compactWidth: boolean = false;
  @Param sessionId: string = '';
  @Param subagents: ChatSubagentSummary[] = [];
  @Param onOpenRoute?: (routeName: string) => void = undefined;
  @Param onInteractionEnded?: InteractionEndedHandler = undefined;
  @Param onPreviewImage?: (item: ChatContextImageItem, fallbackList?: ChatContextImageItem[]) => void = undefined;
  @Param onQuoteImage?: (item: ChatContextImageItem) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private expanded: boolean = false;
  @Local private userToggled: boolean = false;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  // The collapse policy set in settings must win until the user explicitly taps this card.
  // `auto` keeps every result collapsed — including a failed one — and the summary row carries the
  // red failure label so the reader still sees what happened without opening the output.
  private resolveExpanded(): boolean {
    if (this.userToggled) {
      return this.expanded;
    }
    return this.focus.agentCollapsePolicy === 'always_expand' && this.hasDetail();
  }

  private stageLabel(): string {
    if (this.row.status === 'ended') {
      if (this.row.outcome === 'failed') {
        return '失败';
      }
      if (this.row.outcome === 'interrupted') {
        return '已中断';
      }
      return '完成';
    }
    switch (this.row.toolStage) {
      case 'awaiting_approval':
        return '待审批';
      case 'executing':
        return '执行中';
      default:
        return '解析入参';
    }
  }

  private stageColor(): string {
    if (this.row.status === 'ended' && this.row.outcome === 'failed') {
      return this.palette().dangerRed;
    }
    if (this.row.status === 'running') {
      return this.row.toolStage === 'awaiting_approval'
        ? this.palette().warningAmber
        : this.palette().textSecondary;
    }
    return this.palette().textTertiary;
  }

  private singleLine(value: string): string {
    let out: string = '';
    for (let i = 0; i < value.length; i++) {
      const ch: string = value.charAt(i);
      out += (ch === '\n' || ch === '\r' || ch === '\t') ? ' ' : ch;
    }
    return out.trim();
  }

  private summaryLine(): string {
    if (this.row.toolSummary.length > 0) {
      const flattened: string = this.singleLine(this.row.toolSummary);
      return flattened.length > 120 ? `${flattened.substring(0, 120)}…` : flattened;
    }
    if (this.row.hasFileCard && this.row.filePath.length > 0) {
      return this.row.filePath;
    }
    if (this.row.toolInput.length > 0) {
      const flattened: string = this.singleLine(this.row.toolInput);
      if (flattened.length > 0) {
        return flattened.length > 120 ? `${flattened.substring(0, 120)}…` : flattened;
      }
    }
    if (this.row.filePath.length > 0) {
      return this.row.filePath;
    }
    return this.row.status === 'running' ? '等待工具入参' : '未记录参数';
  }

  private hasUnknownDisplay(): boolean {
    return this.row.planReview === undefined &&
      this.row.smartUiPayload !== undefined &&
      this.row.smartUiPayload.kind === 'unknown_display';
  }

  private hasStructuredDetail(): boolean {
    return this.row.todoItems.length > 0 ||
      this.row.agentCall !== undefined ||
      this.row.skillCall !== undefined;
  }

  private hasDetail(): boolean {
    return this.cleanedOutput().length > 0 ||
      this.cleanedError().length > 0 ||
      this.row.toolNote.length > 0 ||
      this.row.planReview !== undefined ||
      this.hasStructuredDetail() ||
      this.hasUnknownDisplay();
  }

  private openFilePreview(): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.focus.openWorkspaceFile(this.row.filePath, true, this.row.fileTransitionId);
    });
  }

  private openDiffPreview(): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.focus.openWorkspaceDiff(this.row.filePath, true, this.row.diffTransitionId);
    });
  }

  private openTasksWorkspace(): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.focus.openWorkspaceTasks(true);
    });
  }

  private findSubagentSummary(agentId: string): ChatSubagentSummary | undefined {
    if (agentId.length === 0) {
      return undefined;
    }
    for (let i: number = 0; i < this.subagents.length; i++) {
      if (this.subagents[i].agentId === agentId) {
        return this.subagents[i];
      }
    }
    return undefined;
  }

  private openSubagent(agentId: string, title: string, taskId: string): void {
    if (agentId.length === 0) {
      return;
    }
    this.getUIContext().animateTo({ curve: MotionCurves.springSheet() }, () => {
      this.focus.openWorkspaceTasks(false);
      this.focus.openSubagentModal(agentId, title, taskId);
    });
  }

  private isStandaloneSubagentCard(): boolean {
    return this.row.hasSubagent && this.row.primarySubagentId.length > 0 &&
      !this.row.hasFileCard && this.row.planReview === undefined;
  }

  private subagentStatusLabel(summary: ChatSubagentSummary | undefined): string {
    if (summary !== undefined) {
      if (summary.isRunning) {
        return summary.phase === 'suspended' ? '挂起' : '运行中';
      }
      if (summary.outcome === 'failed') {
        return '失败';
      }
      if (summary.outcome === 'timed_out') {
        return '超时';
      }
      if (summary.outcome === 'killed') {
        return '已停止';
      }
      if (summary.outcome === 'lost') {
        return '已断开';
      }
      return '已完成';
    }
    return this.stageLabel();
  }

  private subagentStatusColor(summary: ChatSubagentSummary | undefined): string {
    if (summary !== undefined) {
      if (summary.isRunning) {
        return this.palette().warningAmber;
      }
      if (summary.outcome === 'failed' || summary.outcome === 'timed_out' ||
        summary.outcome === 'killed' || summary.outcome === 'lost') {
        return this.palette().dangerRed;
      }
      return this.palette().successGreen;
    }
    return this.stageColor();
  }

  private subagentStatusBg(summary: ChatSubagentSummary | undefined): string {
    if (summary !== undefined) {
      if (summary.isRunning) {
        return this.palette().warningAmberSoft;
      }
      if (summary.outcome === 'failed' || summary.outcome === 'timed_out' ||
        summary.outcome === 'killed' || summary.outcome === 'lost') {
        return this.palette().dangerRedSoft;
      }
      return this.palette().successGreenSoft;
    }
    return this.palette().surfaceSubtle;
  }

  private subagentEntryTitle(ref: ToolCallAgentRef, summary: ChatSubagentSummary | undefined, multi: boolean): string {
    if (summary !== undefined && summary.title.length > 0 && summary.title !== summary.agentId) {
      return summary.title;
    }
    const rowSummary: string = this.summaryLine();
    if (!multi && rowSummary.length > 0 && rowSummary !== '未记录参数' && rowSummary !== '等待工具入参') {
      return rowSummary;
    }
    if (ref.swarmIndex !== undefined) {
      return `Swarm #${ref.swarmIndex + 1} · ${ref.agentId}`;
    }
    return ref.agentId;
  }

  private subagentEntryMeta(ref: ToolCallAgentRef, summary: ChatSubagentSummary | undefined): string {
    const parts: string[] = [];
    const roleLabel: string = ref.swarmIndex !== undefined
      ? `Swarm #${ref.swarmIndex + 1}`
      : (ref.role === 'member' ? 'Swarm 成员' : '子代理');
    parts.push(roleLabel);
    const model: string = summary !== undefined ? shortSubagentModel(summary.model) : '';
    if (model.length > 0) {
      parts.push(model);
    }
    if (summary !== undefined && summary.detached) {
      parts.push('后台');
    }
    parts.push(ref.agentId);
    return parts.join(' · ');
  }

  private subagentRefsToRender(): ToolCallAgentRef[] {
    if (this.row.subagentRefs.length > 0) {
      return this.row.subagentRefs;
    }
    if (this.row.primarySubagentId.length > 0) {
      return [{
        agentId: this.row.primarySubagentId,
        role: 'child',
        taskId: this.row.primarySubagentTaskId.length > 0 ? this.row.primarySubagentTaskId : undefined
      }];
    }
    return [];
  }

  private toggleExpanded(): void {
    if (!this.hasDetail()) {
      return;
    }
    const next: boolean = !this.resolveExpanded();
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.expanded = next;
      this.userToggled = true;
    });
  }

  @Builder
  private renderSummaryRow(): void {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(12)
        .fontColor([this.hasDetail() ? this.palette().textTertiary : Color.Transparent])
        .rotate({ angle: this.resolveExpanded() ? 90 : 0 })
        .animation({ curve: MotionCurves.springMicro() })
      Text(this.row.toolName.length > 0 ? this.row.toolName : 'Tool')
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale, 15))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().textPrimary)
        .maxLines(1)
      if (this.row.hasSubagent) {
        Text(this.row.subagentLabel)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
          .fontColor(this.palette().textSecondary)
      }
      Text(this.summaryLine())
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
        .fontColor(this.palette().textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.row.hasDiff) {
        if (this.row.additions !== undefined) {
          Text(`+${this.row.additions}`)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().successGreen)
        }
        if (this.row.deletions !== undefined) {
          Text(`-${this.row.deletions}`)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().dangerRed)
        }
      }
      Text(this.stageLabel())
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontWeight(this.row.status === 'ended' && this.row.outcome === 'failed'
          ? FontWeight.Medium
          : FontWeight.Normal)
        .fontColor(this.stageColor())
    }
    .width('100%')
    .padding({ top: 5, bottom: 5 })
    .onClick(() => {
      this.toggleExpanded();
    })
  }

  @Builder
  private renderFileCard(): void {
    Row({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.doc_text'))
        .fontSize(14)
        .fontColor([this.palette().textSecondary])
      Column({ space: 1 }) {
        Text(this.row.shortFileName)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 15))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.row.filePath)
          .fontSize(scaleFontSize(10, this.prefs.appFontScale, 13))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .ellipsisMode(EllipsisMode.CENTER)
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Text(this.row.hasDiff ? '查看改动' : '打开文件')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
    .geometryTransition(this.row.hasDiff ? this.row.diffTransitionKey : this.row.fileTransitionKey)
    .onClick(() => {
      if (this.row.hasDiff) {
        this.openDiffPreview();
      } else {
        this.openFilePreview();
      }
    })
  }

  @Builder
  private renderSubagentRefRow(ref: ToolCallAgentRef, multi: boolean): void {
    Row({ space: 8 }) {
      if (this.findSubagentSummary(ref.agentId)?.isRunning === true ||
        (this.findSubagentSummary(ref.agentId) === undefined && this.row.isRunning)) {
        LoadingProgress()
          .width(12)
          .height(12)
          .color(this.palette().warningAmber)
      } else {
        Row()
          .width(7)
          .height(7)
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.subagentStatusColor(this.findSubagentSummary(ref.agentId)))
      }

      Column({ space: 2 }) {
        Text(this.subagentEntryTitle(ref, this.findSubagentSummary(ref.agentId), multi))
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale, 16))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .maxLines(multi ? 1 : 2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.subagentEntryMeta(ref, this.findSubagentSummary(ref.agentId)))
          .fontSize(scaleFontSize(10, this.prefs.appFontScale, 13))
          .fontFamily('HarmonyOS Sans Mono')
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row({ space: 6 }) {
        Text(this.subagentStatusLabel(this.findSubagentSummary(ref.agentId)))
          .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.subagentStatusColor(this.findSubagentSummary(ref.agentId)))
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.subagentStatusBg(this.findSubagentSummary(ref.agentId)))
        Row({ space: 2 }) {
          Text('查看')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accentLink)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(11)
            .fontColor([this.palette().accentLink])
        }
        .alignItems(VerticalAlign.Center)
      }
      .flexShrink(0)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(multi ? this.palette().canvasBg : this.palette().surfaceSubtle)
    .border({ width: 0.5, color: this.palette().borderHairline })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      const summary: ChatSubagentSummary | undefined = this.findSubagentSummary(ref.agentId);
      const title: string = this.subagentEntryTitle(ref, summary, multi);
      const taskId: string = summary !== undefined && summary.taskId.length > 0
        ? summary.taskId
        : (ref.taskId ?? this.row.primarySubagentTaskId);
      this.openSubagent(ref.agentId, title, taskId);
    })
  }

  @Builder
  private renderSubagentCard(): void {
    Column({ space: 6 }) {
      if (this.subagentRefsToRender().length > 1) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.person_2'))
            .fontSize(13)
            .fontColor([this.palette().accentBlue])
          Text(`${this.row.toolName.length > 0 ? this.row.toolName : '子代理组'} · 共 ${this.subagentRefsToRender().length} 个子代理`)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.hasDetail()) {
            Text(this.resolveExpanded() ? '收起日志' : '调用日志')
              .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .onClick(() => {
                this.toggleExpanded();
              })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Column({ space: 5 }) {
          ForEach(this.subagentRefsToRender(), (ref: ToolCallAgentRef) => {
            this.renderSubagentRefRow(ref, true)
          }, (ref: ToolCallAgentRef) => ref.agentId)
        }
        .width('100%')
      } else if (this.subagentRefsToRender().length === 1) {
        this.renderSubagentRefRow(this.subagentRefsToRender()[0], false)
        Row({ space: 10 }) {
          if (this.hasDetail()) {
            Text(this.resolveExpanded() ? '收起启动记录' : '查看启动记录')
              .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
              .padding({ left: 4, right: 6, top: 2, bottom: 2 })
              .onClick(() => {
                this.toggleExpanded();
              })
          }
          Row({ space: 2 }) {
            Text('任务页')
              .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
              .fontColor(this.palette().accentLink)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(10)
              .fontColor([this.palette().accentLink])
          }
          .alignItems(VerticalAlign.Center)
          .padding({ left: 4, right: 6, top: 2, bottom: 2 })
          .onClick(() => {
            this.openTasksWorkspace();
          })
          Blank()
        }
        .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(this.subagentRefsToRender().length > 1 ? 8 : 0)
    .borderRadius(this.subagentRefsToRender().length > 1 ? KimiRadius.SM : 0)
    .backgroundColor(this.subagentRefsToRender().length > 1 ? this.palette().surfaceSubtle : Color.Transparent)
  }

  private toolSourceLabel(): string {
    return this.row.toolName.length > 0 ? `工具输出 · ${this.row.toolName}` : '工具输出';
  }

  private cleanedOutput(): string {
    return stripAnsiCodes(this.row.combinedOutput);
  }

  private cleanedError(): string {
    return stripAnsiCodes(this.row.toolError);
  }

  private notifySelectionAction(kind: SelectionActionKind): void {
    try {
      this.getUIContext().getPromptAction().showToast({
        message: selectionActionNotice(kind),
        duration: 1800
      });
    } catch (_err) {
    }
  }

  private todoDoneCount(): number {
    let done: number = 0;
    for (let i: number = 0; i < this.row.todoItems.length; i++) {
      if (this.row.todoItems[i].status === 'done') {
        done += 1;
      }
    }
    return done;
  }

  private todoStatusText(status: ToolTodoStatus): string {
    if (status === 'done') {
      return '已完成';
    }
    if (status === 'in_progress') {
      return '进行中';
    }
    return '待办';
  }

  private todoStatusColor(status: ToolTodoStatus): string {
    if (status === 'done') {
      return this.palette().successGreen;
    }
    if (status === 'in_progress') {
      return this.palette().warningAmber;
    }
    return this.palette().textTertiary;
  }

  private todoStatusSoftBg(status: ToolTodoStatus): string {
    if (status === 'done') {
      return this.palette().successGreenSoft;
    }
    if (status === 'in_progress') {
      return this.palette().warningAmberSoft;
    }
    return this.palette().canvasBg;
  }

  @Builder
  private renderTodoListDetail(): void {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Text('任务清单')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
        Text(`${this.todoDoneCount()}/${this.row.todoItems.length}`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
        Blank()
        Row({ space: 2 }) {
          Text('任务页')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accentLink)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(11)
            .fontColor([this.palette().accentLink])
        }
        .alignItems(VerticalAlign.Center)
        .padding({ left: 6, right: 2, top: 2, bottom: 2 })
        .onClick(() => {
          this.openTasksWorkspace();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Progress({
        value: this.todoDoneCount(),
        total: Math.max(1, this.row.todoItems.length),
        type: ProgressType.Linear
      })
        .width('100%')
        .height(3)
        .color(this.palette().progressFill)
        .backgroundColor(this.palette().progressTrack)

      Column({ space: 4 }) {
        ForEach(this.row.todoItems, (entry: ToolTodoEntry) => {
          Row({ space: 6 }) {
            if (entry.status === 'done') {
              SymbolGlyph($r('sys.symbol.checkmark_circle'))
                .fontSize(12)
                .fontColor([this.todoStatusColor(entry.status)])
                .margin({ top: 2 })
                .flexShrink(0)
            } else if (entry.status === 'in_progress') {
              SymbolGlyph($r('sys.symbol.circle_fill'))
                .fontSize(8)
                .fontColor([this.todoStatusColor(entry.status)])
                .margin({ top: 4, left: 2, right: 2 })
                .flexShrink(0)
            } else {
              Row()
                .width(10)
                .height(10)
                .borderRadius(5)
                .border({ width: 1.5, color: this.todoStatusColor(entry.status) })
                .margin({ top: 3, left: 1, right: 1 })
                .flexShrink(0)
            }
            Text(entry.title)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 15))
              .lineHeight(scaleLineHeight(17, this.prefs.appFontScale, 21))
              .fontColor(entry.status === 'done'
                ? this.palette().textTertiary
                : this.palette().textPrimary)
              .decoration({
                type: entry.status === 'done' ? TextDecorationType.LineThrough : TextDecorationType.None
              })
              .layoutWeight(1)
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.todoStatusText(entry.status))
              .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.todoStatusColor(entry.status))
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
              .borderRadius(KimiRadius.PILL)
              .backgroundColor(this.todoStatusSoftBg(entry.status))
              .flexShrink(0)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        }, (entry: ToolTodoEntry, index: number) => `todo-${index}-${entry.status}-${entry.title}`)
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(KimiRadius.XS)
    .backgroundColor(this.palette().surfaceSubtle)
    .border({ width: 0.5, color: this.palette().borderHairline })
  }

  @Builder
  private renderAgentCallDetail(detail: ToolAgentCallDetail): void {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.person_2'))
          .fontSize(13)
          .fontColor([this.palette().accentBlue])
          .flexShrink(0)
        Text(detail.agentName.length > 0 ? detail.agentName : '子代理调用')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 15))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 0 })
          .flexShrink(1)
        if (detail.background !== undefined) {
          Text(detail.background ? '后台运行' : '同步执行')
            .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(detail.background ? this.palette().warningAmber : this.palette().textSecondary)
            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(detail.background ? this.palette().warningAmberSoft : this.palette().canvasBg)
            .flexShrink(0)
        }
        Blank()
        Row({ space: 2 }) {
          Text('任务页')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accentLink)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(11)
            .fontColor([this.palette().accentLink])
        }
        .alignItems(VerticalAlign.Center)
        .padding({ left: 6, right: 2, top: 2, bottom: 2 })
        .flexShrink(0)
        .onClick(() => {
          this.openTasksWorkspace();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (detail.prompt.length > 0) {
        RichSelectablePlainText({
          text: detail.prompt,
          fontSize: scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 15),
          lineHeight: scaleLineHeight(17, this.prefs.appFontScale, 22),
          fontColor: this.palette().textSecondary,
          maxLines: 12,
          selectionMode: 'fallback',
          focus: this.focus,
          sourceLabel: this.toolSourceLabel(),
          onSelectionAction: (kind: SelectionActionKind) => {
            this.notifySelectionAction(kind);
          }
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(KimiRadius.XS)
    .backgroundColor(this.palette().surfaceSubtle)
    .border({ width: 0.5, color: this.palette().borderHairline })
  }

  @Builder
  private renderSkillCallDetail(detail: ToolSkillCallDetail): void {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.wand_and_stars'))
          .fontSize(13)
          .fontColor([this.palette().accentBlue])
          .flexShrink(0)
        Text('技能调用')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .flexShrink(0)
        if (detail.skillName.length > 0) {
          Text(detail.skillName)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accentBlue)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(this.palette().accentBlueSoft)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .flexShrink(1)
        }
        Blank()
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (detail.args.length > 0) {
        Row({ space: 6 }) {
          Text('参数')
            .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .flexShrink(0)
          Column() {
            RichSelectablePlainText({
              text: detail.args,
              fontSize: scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 15),
              lineHeight: scaleLineHeight(16, this.prefs.appFontScale, 21),
              fontColor: this.palette().textSecondary,
              fontFamily: MONO_FONT,
              maxLines: 6,
              selectionMode: 'fallback',
              focus: this.focus,
              sourceLabel: this.toolSourceLabel(),
              onSelectionAction: (kind: SelectionActionKind) => {
                this.notifySelectionAction(kind);
              }
            })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(KimiRadius.XS)
    .backgroundColor(this.palette().surfaceSubtle)
    .border({ width: 0.5, color: this.palette().borderHairline })
  }

  @Builder
  private renderDetail(): void {
    Column({ space: 8 }) {
      if (this.row.planReview !== undefined) {
        PlanReviewCard({
          sessionId: this.sessionId,
          interactionId: this.row.interactionId,
          hostId: this.focus.activeHostId,
          row: this.row,
          actionsInDock: true,
          display: this.row.planReview,
          isDark: this.isDark,
          compactHeight: true,
          embedded: true,
          onInteractionEnded: this.onInteractionEnded
        })
      } else if (this.hasUnknownDisplay() && this.row.smartUiPayload !== undefined) {
        SmartUiHost({
          payload: this.row.smartUiPayload,
          isDark: this.isDark,
          focus: this.focus
        })
      }

      if (this.row.todoItems.length > 0) {
        this.renderTodoListDetail()
      }
      if (this.row.agentCall !== undefined) {
        this.renderAgentCallDetail(this.row.agentCall)
      }
      if (this.row.skillCall !== undefined) {
        this.renderSkillCallDetail(this.row.skillCall)
      }

      if (this.cleanedOutput().length > 0) {
        Column() {
          RichSelectablePlainText({
            text: this.cleanedOutput(),
            fontSize: scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 16),
            lineHeight: scaleLineHeight(16, this.prefs.appFontScale, 22),
            fontColor: this.palette().textSecondary,
            fontFamily: MONO_FONT,
            maxLines: 24,
            selectionMode: 'fallback',
            focus: this.focus,
            sourceLabel: this.toolSourceLabel(),
            onSelectionAction: (kind: SelectionActionKind) => {
              this.notifySelectionAction(kind);
            }
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .borderRadius(KimiRadius.XS)
        .backgroundColor(this.palette().surfaceSubtle)
      }

      if (this.cleanedError().length > 0) {
        Column() {
          RichSelectablePlainText({
            text: this.cleanedError(),
            fontSize: scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 16),
            lineHeight: scaleLineHeight(16, this.prefs.appFontScale, 22),
            fontColor: this.palette().dangerRed,
            fontFamily: MONO_FONT,
            selectionMode: 'fallback',
            focus: this.focus,
            sourceLabel: this.toolSourceLabel(),
            onSelectionAction: (kind: SelectionActionKind) => {
              this.notifySelectionAction(kind);
            }
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .borderRadius(KimiRadius.XS)
        .backgroundColor(this.palette().dangerRedSoft)
      }

      if (this.row.toolNote.length > 0) {
        RichSelectablePlainText({
          text: this.row.toolNote,
          fontSize: scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 16),
          lineHeight: scaleLineHeight(16, this.prefs.appFontScale, 22),
          fontColor: this.palette().textTertiary,
          selectionMode: 'fallback',
          focus: this.focus,
          sourceLabel: this.toolSourceLabel(),
          onSelectionAction: (kind: SelectionActionKind) => {
            this.notifySelectionAction(kind);
          }
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .transition(TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: -4 }))
      .animation({ curve: MotionCurves.springMicro() }))
  }

  build() {
    Column({ space: 6 }) {
      if (this.isStandaloneSubagentCard()) {
        this.renderSubagentCard()
      } else {
        this.renderSummaryRow()

        if (this.row.hasFileCard && this.row.planReview === undefined) {
          this.renderFileCard()
        } else if (this.row.hasSubagent && this.row.primarySubagentId.length > 0 && this.row.planReview === undefined) {
          this.renderSubagentCard()
        }
      }

      if (this.row.contextImages.length > 0) {
        ContextImageGrid({
          images: this.row.contextImages,
          isDark: this.isDark,
          onPreview: this.onPreviewImage,
          onQuote: this.onQuoteImage
        })
      }

      if (this.resolveExpanded()) {
        this.renderDetail()
      } else if (this.row.planReview !== undefined) {
        PlanReviewCard({
          sessionId: this.sessionId,
          interactionId: this.row.interactionId,
          hostId: this.focus.activeHostId,
          row: this.row,
          actionsInDock: true,
          display: this.row.planReview,
          isDark: this.isDark,
          compactHeight: true,
          embedded: true,
          onInteractionEnded: this.onInteractionEnded
        })
      } else if (this.hasUnknownDisplay() && this.row.smartUiPayload !== undefined) {
        SmartUiHost({
          payload: this.row.smartUiPayload,
          isDark: this.isDark,
          focus: this.focus
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ right: 20 })
  }
}
