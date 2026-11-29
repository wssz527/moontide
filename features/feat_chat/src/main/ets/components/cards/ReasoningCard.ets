import {
  getKimiPalette,
  KimiColorPalette,
  KimiTypography,
  MotionCurves,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { WorkspaceFocusStore } from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { ChatRowModel } from '../../models/ChatRowModels';
import { firstMeaningfulLine } from '../../models/ChatTextSegments';
import { RichMarkdownContent } from './RichMarkdownContent';

const TICK_INTERVAL_MS: number = 1000;

@ComponentV2
export struct ReasoningCard {
  @Param row: ChatRowModel = new ChatRowModel();
  @Param isDark: boolean = false;
  // Read from the shared store instead of a copied value: `agentCollapsePolicy` is an `@Trace` field,
  // so a settings change updates this mounted card in place without re-keying the whole list.
  @Require @Param focus: WorkspaceFocusStore;
  @Param isLive: boolean = false;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private nowMs: number = Date.now();

  private tickTimer: number = -1;
  private localStartMs: number = 0;

  aboutToAppear(): void {
    if (this.isLive && this.localStartMs === 0) {
      this.localStartMs = Date.now();
    }
    this.syncTicker();
  }

  aboutToDisappear(): void {
    this.stopTicker();
  }

  @Monitor('isLive')
  onLiveChanged(): void {
    if (this.isLive) {
      if (this.localStartMs === 0) {
        this.localStartMs = Date.now();
      }
      this.syncTicker();
      return;
    }
    this.stopTicker();
    this.nowMs = Date.now();
  }

  private syncTicker(): void {
    this.nowMs = Date.now();
    if (!this.isLive || this.tickTimer >= 0) {
      return;
    }
    this.tickTimer = setInterval(() => {
      this.nowMs = Date.now();
    }, TICK_INTERVAL_MS);
  }

  private stopTicker(): void {
    if (this.tickTimer >= 0) {
      clearInterval(this.tickTimer);
      this.tickTimer = -1;
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  // `auto` is the calm default for thinking too: a trace — live or restored — stays on its one-line
  // 「正在思考 / 已思考」summary with the first meaningful line, and the full trace is one tap away.
  // Only the explicit "always expand" policy opens it by itself.
  private resolveExpanded(): boolean {
    if (this.row.reasoningUserToggled) {
      return this.row.reasoningExpanded;
    }
    return this.focus.agentCollapsePolicy === 'always_expand';
  }

  private startedMs(): number {
    if (this.row.reasoningStartedMs > 0) {
      return this.row.reasoningStartedMs;
    }
    return this.localStartMs;
  }

  // Live counter: the one-second ticker keeps `nowMs` moving.
  private liveElapsedMs(): number {
    const started: number = this.startedMs();
    if (started <= 0) {
      return 0;
    }
    const elapsed: number = this.nowMs - started;
    return elapsed > 0 ? elapsed : 0;
  }

  // Restored trace: only the pair the row recorded itself may measure it. The wall clock is never a
  // substitute, so a historical trace without stamps honestly reports nothing.
  private restoredElapsedMs(): number {
    const started: number = this.row.reasoningStartedMs;
    const stopped: number = this.row.reasoningStoppedMs;
    if (started <= 0 || stopped <= 0) {
      return -1;
    }
    const elapsed: number = stopped - started;
    return elapsed >= 0 ? elapsed : -1;
  }

  private reportedDurationMs(): number {
    const reported: number | undefined = this.row.durationMs;
    return reported !== undefined && Number.isFinite(reported) && reported >= 0 ? reported : -1;
  }

  // Protocol `duration_ms` is authoritative whenever it is present, `0` included: a zero-length trace
  // reads 「已思考不到 1s」 instead of falling back to a clock it never measured.
  private durationMs(): number {
    const reported: number = this.reportedDurationMs();
    if (reported >= 0) {
      return reported;
    }
    return this.restoredElapsedMs();
  }

  private durationLabel(): string {
    if (this.isLive) {
      const started: number = this.startedMs();
      if (started <= 0) {
        return '思考中';
      }
      const seconds: number = Math.floor(this.liveElapsedMs() / 1000);
      return `正在思考 ${seconds}s`;
    }
    const duration: number = this.durationMs();
    if (duration < 0) {
      return '思考过程';
    }
    if (duration < 900) {
      return '已思考不到 1s';
    }
    return `已思考 ${Math.round(duration / 1000)}s`;
  }

  private summaryLine(): string {
    const line: string = firstMeaningfulLine(this.row.text, 46);
    if (line.length > 0) {
      return line;
    }
    return this.isLive ? '正在推理…' : '';
  }

  private sourceLabel(): string {
    return this.row.turnNumber > 0 ? `第 ${this.row.turnNumber} 轮 · 思考过程` : '思考过程';
  }

  private toggleExpanded(): void {
    const next: boolean = !this.resolveExpanded();
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.row.reasoningExpanded = next;
      this.row.reasoningUserToggled = true;
    });
  }

  build() {
    Column({ space: 4 }) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(11)
          .fontColor([this.palette().textTertiary])
          .rotate({ angle: this.resolveExpanded() ? 90 : 0 })
          .animation({ curve: MotionCurves.springMicro() })
        Text(this.durationLabel())
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale, 15))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isLive ? this.palette().textSecondary : this.palette().textTertiary)
          .maxLines(1)
        if (!this.resolveExpanded() && this.summaryLine().length > 0) {
          Text(this.summaryLine())
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        } else {
          Blank()
        }
        if (this.isLive) {
          Row()
            .width(5)
            .height(5)
            .borderRadius(3)
            .backgroundColor(this.palette().textSecondary)
        }
      }
      .width('100%')
      .padding({ top: 4, bottom: 4 })
      .accessibilityText(`${this.durationLabel()}，${this.resolveExpanded() ? '点击折叠' : '点击展开'}`)
      .onClick(() => {
        this.toggleExpanded();
      })

      if (this.resolveExpanded()) {
        if (this.row.text.length > 0) {
          Column() {
            RichMarkdownContent({
              text: this.row.text,
              contentKey: `${this.row.rowKey}-reason-r${this.row.textRevision}`,
              isDark: this.isDark,
              focus: this.focus,
              sessionId: this.row.sessionId,
              hostId: this.row.hostId,
              sourceLabel: this.sourceLabel(),
              selectable: !this.isLive,
              bodyFontSize: KimiTypography.CAPTION,
              bodyLineHeight: 20,
              blockSpacing: 6,
              compactHeadings: true,
              mutedTone: true,
              showBlockActions: false,
              renderImages: false
            })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 2, top: 2, bottom: 2 })
          .transition(TransitionEffect.OPACITY
            .combine(TransitionEffect.translate({ y: -4 }))
            .animation({ curve: MotionCurves.springMicro() }))
        } else {
          Text(this.isLive ? '正在推理…' : '（没有记录思考过程）')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .wordBreak(WordBreak.BREAK_WORD)
            .width('100%')
            .padding({ left: 2, top: 2, bottom: 2 })
            .transition(TransitionEffect.OPACITY
              .combine(TransitionEffect.translate({ y: -4 }))
              .animation({ curve: MotionCurves.springMicro() }))
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 10, right: 20 })
    .border({ width: { left: 1 }, color: this.palette().borderHairline })
  }
}