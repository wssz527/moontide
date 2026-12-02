import {
  getKimiPalette,
  KimiColorPalette,
  KimiTypography,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize
} from '@kimi/core_design';
import { WorkspaceFocusStore } from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { InteractionEndedHandler } from '../../models/ChatInteractionModels';
import { ChatRowModel } from '../../models/ChatRowModels';
import { ChatContextImageItem } from '../../models/ChatContextImages';
import { toolDisplayName } from '../../models/ChatToolPresentation';
import { ContextImageGrid } from './ContextImageThumbnail';
import { ReasoningCard } from './ReasoningCard';
import { ToolCallCard } from './ToolCallCard';

const MAX_NAME_KINDS: number = 4;

// A run of consecutive tool calls in one turn reads as one line of work instead of one card per
// step. The run keeps the individual rows as children, so a streamed frame still lands on the tool
// that produced it while the list shows a single summary.
@ComponentV2
export struct ToolGroupCard {
  @Param row: ChatRowModel = new ChatRowModel();
  @Param isDark: boolean = false;
  @Require @Param focus: WorkspaceFocusStore;
  @Param compactWidth: boolean = false;
  @Param sessionId: string = '';
  @Param onOpenRoute?: (routeName: string) => void = undefined;
  @Param onInteractionEnded?: InteractionEndedHandler = undefined;
  @Param onPreviewImage?: (item: ChatContextImageItem, fallbackList?: ChatContextImageItem[]) => void = undefined;
  @Param onQuoteImage?: (item: ChatContextImageItem) => void = undefined;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  // `auto` is the calm default: the run stays on its summary line and the individual summaries are
  // one tap away. Only the explicit "always expand" policy opens it by itself.
  private resolveExpanded(): boolean {
    if (this.row.groupUserToggled) {
      return this.row.groupExpanded;
    }
    return this.focus.agentCollapsePolicy === 'always_expand';
  }

  private toolRows(): ChatRowModel[] {
    const tools: ChatRowModel[] = [];
    for (let i = 0; i < this.row.groupChildren.length; i++) {
      const child: ChatRowModel = this.row.groupChildren[i];
      if (child.kind === 'tool_call') {
        tools.push(child);
      }
    }
    return tools;
  }

  // Only a tool names the running step: a trace that is still open when the next call arrives sits
  // in the same run and must not turn the headline into 「正在执行 工具」.
  private runningTool(): ChatRowModel | undefined {
    for (let i = 0; i < this.row.groupChildren.length; i++) {
      const child: ChatRowModel = this.row.groupChildren[i];
      if (child.kind === 'tool_call' && child.status === 'running') {
        return child;
      }
    }
    return undefined;
  }

  private failedCount(): number {
    let failed: number = 0;
    for (let i = 0; i < this.row.groupChildren.length; i++) {
      const child: ChatRowModel = this.row.groupChildren[i];
      if (child.kind === 'tool_call' && child.status === 'ended' && child.outcome === 'failed') {
        failed += 1;
      }
    }
    return failed;
  }

  private headline(): string {
    const running: ChatRowModel | undefined = this.runningTool();
    if (running !== undefined) {
      return `正在执行 ${toolDisplayName(running.toolName)}`;
    }
    return `已执行 ${this.toolRows().length} 个工具`;
  }

  private nameSummary(): string {
    const counts: Map<string, number> = new Map<string, number>();
    const order: string[] = [];
    const tools: ChatRowModel[] = this.toolRows();
    for (let i = 0; i < tools.length; i++) {
      const name: string = toolDisplayName(tools[i].toolName);
      const current: number | undefined = counts.get(name);
      if (current === undefined) {
        order.push(name);
      }
      counts.set(name, (current ?? 0) + 1);
    }
    let summary: string = '';
    const shown: number = order.length < MAX_NAME_KINDS ? order.length : MAX_NAME_KINDS;
    for (let i = 0; i < shown; i++) {
      const name: string = order[i];
      const count: number = counts.get(name) ?? 1;
      const part: string = count > 1 ? `${name} ×${count}` : name;
      summary = summary.length === 0 ? part : `${summary} · ${part}`;
    }
    if (order.length > shown) {
      summary = `${summary} · 等 ${order.length} 种`;
    }
    return summary;
  }

  private toggleExpanded(): void {
    const next: boolean = !this.resolveExpanded();
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.row.groupExpanded = next;
      this.row.groupUserToggled = true;
    });
  }

  @Builder
  private renderSummaryRow(): void {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(12)
        .fontColor([this.palette().textTertiary])
        .rotate({ angle: this.resolveExpanded() ? 90 : 0 })
        .animation({ curve: MotionCurves.springMicro() })
      Text(this.headline())
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale, 15))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().textPrimary)
        .maxLines(1)
      if (this.runningTool() !== undefined) {
        Row()
          .width(5)
          .height(5)
          .borderRadius(3)
          .backgroundColor(this.palette().textSecondary)
      }
      Text(this.nameSummary())
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
        .fontColor(this.palette().textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.failedCount() > 0) {
        Text(`失败 ${this.failedCount()}`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().dangerRed)
      }
    }
    .width('100%')
    .padding({ top: 5, bottom: 5 })
    .accessibilityText(`${this.headline()}，${this.nameSummary()}，${this.resolveExpanded() ? '点击折叠' : '点击展开'}`)
    .onClick(() => {
      this.toggleExpanded();
    })
  }

  build() {
    Column({ space: 4 }) {
      this.renderSummaryRow()

      if (!this.resolveExpanded() && this.row.contextImages.length > 0) {
        ContextImageGrid({
          images: this.row.contextImages,
          isDark: this.isDark,
          onPreview: this.onPreviewImage,
          onQuote: this.onQuoteImage
        })
      }

      if (this.resolveExpanded()) {
        Column({ space: 4 }) {
          ForEach(this.row.groupChildren, (child: ChatRowModel) => {
            if (child.kind === 'reasoning') {
              ReasoningCard({
                row: child,
                isDark: this.isDark,
                focus: this.focus,
                isLive: child.isRunning
              })
            } else {
              ToolCallCard({
                row: child,
                isDark: this.isDark,
                focus: this.focus,
                compactWidth: this.compactWidth,
                sessionId: this.sessionId,
                onOpenRoute: this.onOpenRoute,
                onInteractionEnded: this.onInteractionEnded,
                onPreviewImage: this.onPreviewImage,
                onQuoteImage: this.onQuoteImage
              })
            }
          }, (child: ChatRowModel) => child.rowKey)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 2, top: 2 })
        .transition(TransitionEffect.OPACITY
          .combine(TransitionEffect.translate({ y: -4 }))
          .animation({ curve: MotionCurves.springMicro() }))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ right: 20 })
  }
}
