import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  RowPressFeedback,
  scaleChromeFontSize
} from '@kimi/core_design';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { ChatSubagentSummary, shortSubagentModel } from '../../models/ChatRowModels';

@ComponentV2
export struct SubagentDockStrip {
  @Param subagents: ChatSubagentSummary[] = [];
  @Require @Param sessionId: string;
  @Param isDark: boolean = false;
  @Param compactHeight: boolean = false;
  @Param onOpenSubagent?: (agentId: string, title: string, taskId: string) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private dismissedSessionId: string = '';

  @Monitor('sessionId')
  onSessionChanged(): void {
    this.dismissedSessionId = '';
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private runningCount(): number {
    let count: number = 0;
    for (let i: number = 0; i < this.subagents.length; i++) {
      if (this.subagents[i].isRunning) {
        count += 1;
      }
    }
    return count;
  }

  private primarySubagent(): ChatSubagentSummary | undefined {
    return this.subagents.length > 0 ? this.subagents[0] : undefined;
  }

  private isVisible(): boolean {
    if (this.subagents.length === 0) {
      return false;
    }
    if (this.runningCount() > 0) {
      return true;
    }
    return this.dismissedSessionId !== this.sessionId;
  }

  private statusDotColor(entry: ChatSubagentSummary): string {
    if (entry.isRunning) {
      return this.palette().warningAmber;
    }
    if (entry.outcome === 'failed' || entry.outcome === 'timed_out' || entry.outcome === 'killed' || entry.outcome === 'lost') {
      return this.palette().dangerRed;
    }
    return this.palette().successGreen;
  }

  private chipTitle(entry: ChatSubagentSummary): string {
    const raw: string = entry.title.trim().length > 0 ? entry.title.trim() : entry.agentId;
    return raw.length > 14 ? `${raw.substring(0, 13)}…` : raw;
  }

  private openEntry(entry: ChatSubagentSummary | undefined): void {
    if (entry === undefined || this.onOpenSubagent === undefined) {
      return;
    }
    this.onOpenSubagent(entry.agentId, entry.title, entry.taskId);
  }

  private runningHeadline(): string {
    const running: number = this.runningCount();
    const total: number = this.subagents.length;
    if (total > running) {
      return `${running} 个子代理运行中 · 共 ${total} 个`;
    }
    return running === 1 ? '1 个子代理运行中' : `${running} 个子代理运行中`;
  }

  private idleSummaryPreview(): string {
    const primary: ChatSubagentSummary | undefined = this.primarySubagent();
    if (primary === undefined) {
      return '';
    }
    const model: string = shortSubagentModel(primary.model);
    if (model.length > 0 && this.subagents.length === 1) {
      return `${primary.title} · ${model}`;
    }
    return primary.title;
  }

  @Builder
  private renderRunningStrip(): void {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Row({ space: 6 }) {
          LoadingProgress()
            .width(12)
            .height(12)
            .color(this.palette().warningAmber)
            .flexShrink(0)
          Text(this.runningHeadline())
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .flexShrink(1)
        }
        .constraintSize({ minHeight: 32 })
        .alignItems(VerticalAlign.Center)
        .padding({ left: 2, right: 6 })
        .borderRadius(KimiRadius.XS)
        .attributeModifier(new RowPressFeedback(this.isDark))
        .onClick(() => {
          this.openEntry(this.primarySubagent());
        })
        .flexShrink(1)

        Blank()

        Row({ space: 2 }) {
          Text('查看全部')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accentLink)
            .maxLines(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(11)
            .fontColor([this.palette().accentLink])
        }
        .constraintSize({ minHeight: 36 })
        .alignItems(VerticalAlign.Center)
        .padding({ left: 8, right: 4 })
        .borderRadius(KimiRadius.XS)
        .attributeModifier(new RowPressFeedback(this.isDark))
        .flexShrink(0)
        .onClick(() => {
          this.openEntry(this.primarySubagent());
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (!this.compactHeight) {
        List({ space: 6 }) {
          Repeat<ChatSubagentSummary>(this.subagents)
            .each((repeatItem: RepeatItem<ChatSubagentSummary>) => {
              ListItem() {
                Row({ space: 5 }) {
                  if (repeatItem.item.isRunning) {
                    LoadingProgress()
                      .width(9)
                      .height(9)
                      .color(this.palette().warningAmber)
                  } else {
                    Row()
                      .width(6)
                      .height(6)
                      .borderRadius(KimiRadius.PILL)
                      .backgroundColor(this.statusDotColor(repeatItem.item))
                  }
                  Text(this.chipTitle(repeatItem.item))
                    .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                    .fontColor(repeatItem.item.isRunning
                      ? this.palette().textPrimary
                      : this.palette().textSecondary)
                    .maxLines(1)
                }
                .constraintSize({ minHeight: 32 })
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(KimiRadius.PILL)
                .backgroundColor(repeatItem.item.isRunning
                  ? this.palette().warningAmberSoft
                  : this.palette().canvasBg)
                .border({ width: 0.5, color: this.palette().borderHairline })
                .onClick(() => {
                  this.openEntry(repeatItem.item);
                })
              }
            })
            .key((item: ChatSubagentSummary) => item.agentId)
        }
        .listDirection(Axis.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .height(34)
      }
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 4, bottom: 7 })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
    .border({ width: 0.5, color: this.palette().borderHairline })
    .animation({ curve: MotionCurves.springMicro() })
  }

  @Builder
  private renderCompletedStrip(): void {
    Row({ space: 6 }) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.person_2'))
          .fontSize(13)
          .fontColor([this.palette().accentBlue])
          .flexShrink(0)
        Text(`子代理 · ${this.subagents.length}`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .flexShrink(0)
        Text(this.idleSummaryPreview())
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 0 })
          .flexShrink(1)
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
        .flexShrink(0)
      }
      .constraintSize({ minHeight: 32 })
      .padding({ left: 4, right: 6 })
      .borderRadius(KimiRadius.XS)
      .alignItems(VerticalAlign.Center)
      .attributeModifier(new RowPressFeedback(this.isDark))
      .layoutWeight(1)
      .onClick(() => {
        this.openEntry(this.primarySubagent());
      })

      Row() {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(13)
          .fontColor([this.palette().textTertiary])
      }
      .width(32)
      .height(32)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .borderRadius(KimiRadius.PILL)
      .attributeModifier(new RowPressFeedback(this.isDark))
      .flexShrink(0)
      .accessibilityText('暂时收起子代理提示条')
      .onClick(() => {
        this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
          this.dismissedSessionId = this.sessionId;
        });
      })
    }
    .width('100%')
    .padding({ left: 6, right: 4, top: 2, bottom: 2 })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
    .animation({ curve: MotionCurves.springMicro() })
  }

  build() {
    if (this.isVisible()) {
      Column() {
        if (this.runningCount() > 0) {
          this.renderRunningStrip()
        } else {
          this.renderCompletedStrip()
        }
      }
      .width('100%')
      .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, bottom: 6 })
    }
  }
}
