import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize
} from '@kimi/core_design';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { QueueItemOrigin, QueueStripItem } from '../../state/LocalPromptQueueStore';

@ComponentV2
export struct PromptQueueStrip {
  @Require @Param items: QueueStripItem[];
  @Param isDark: boolean = false;
  @Param streaming: boolean = false;
  @Param localBusy: boolean = false;
  @Param remoteBusyId: string = '';
  @Param writeEnabled: boolean = true;
  @Param notice: string = '';
  @Param onDispatch?: (promptId: string, origin: QueueItemOrigin) => void = undefined;
  @Param onEdit?: (promptId: string) => void = undefined;
  @Param onCancel?: (promptId: string) => void = undefined;
  @Param onDismissNotice?: () => void = undefined;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  @Builder
  private renderAction(label: string, accessibilityLabel: string, tone: string, enabled: boolean,
    onTap: () => void): void {
    Button(label, { type: ButtonType.Normal })
      .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
      .fontColor(enabled ? tone : this.palette().textTertiary)
      .padding({ left: 8, right: 8 })
      .constraintSize({ minHeight: 36 })
      .accessibilityText(accessibilityLabel)
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(enabled ? this.palette().surfaceHover : Color.Transparent)
      .opacity(enabled ? 1 : 0.45)
      .enabled(enabled)
      .onClick(onTap)
  }

  @Builder
  private renderItem(item: QueueStripItem): void {
    Row({ space: 6 }) {
      Text(item.preview)
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontColor(this.palette().textPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (item.origin === 'remote') {
        Text('远端排队')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
        if (this.remoteBusyId === item.id) {
          LoadingProgress()
            .width(14)
            .height(14)
            .color(this.palette().accentBlue)
        } else {
          this.renderAction('插队', '远端消息插队', this.palette().accentBlue,
            this.writeEnabled && this.streaming && this.remoteBusyId.length === 0, () => {
              this.onDispatch?.(item.id, item.origin);
            })
        }
      } else {
        this.renderAction(this.streaming ? '插队' : '发送', this.streaming ? '排队消息插队' : '发送排队消息',
          this.palette().accentBlue, this.writeEnabled && !this.localBusy, () => {
            this.onDispatch?.(item.id, item.origin);
          })
        this.renderAction('编辑', '编辑排队消息', this.palette().textSecondary, true, () => {
          this.onEdit?.(item.id);
        })
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(12)
            .fontColor([this.palette().textSecondary])
        }
        .width(36)
        .height(36)
        .backgroundColor(this.palette().surfaceHover)
        .accessibilityText('取消排队消息')
        .onClick(() => {
          this.onCancel?.(item.id);
        })
      }
    }
    .width('100%')
    .padding({ left: 8, right: 4, top: 2, bottom: 2 })
    .borderRadius(KimiRadius.XS)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  build() {
    if (this.items.length > 0 || this.localBusy || this.notice.length > 0) {
      Column({ space: 4 }) {
        if (this.items.length > 0 || this.localBusy) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.clock'))
              .fontSize(11)
              .fontColor([this.palette().accentBlue])
            Text(this.localBusy
              ? '正在发送排队消息…'
              : (this.streaming
                ? `${this.items.length} 条消息排队中 · 本轮完成后自动发送`
                : `${this.items.length} 条消息待发送 · 点击「发送」立即提交`))
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
        }

        if (this.items.length > 0) {
          Scroll() {
            Column({ space: 4 }) {
              ForEach(this.items, (item: QueueStripItem) => {
                this.renderItem(item)
              }, (item: QueueStripItem) => `${item.origin}-${item.id}`)
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxHeight: 116 })
          .scrollBar(BarState.Off)
        }

        if (this.notice.length > 0) {
          Row({ space: 6 }) {
            Text(this.notice)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().dangerRed)
              .layoutWeight(1)
            if (this.onDismissNotice !== undefined) {
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(12)
                  .fontColor([this.palette().dangerRed])
              }
              .width(36)
              .height(36)
              .backgroundColor(Color.Transparent)
              .accessibilityText('关闭错误提示')
              .onClick(() => {
                this.onDismissNotice?.();
              })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 6, bottom: 6 })
      .borderRadius(KimiRadius.SM)
      .backgroundColor(this.palette().surfaceSubtle)
      .margin({ bottom: 6 })
      .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springSheet() }))
    }
  }
}
