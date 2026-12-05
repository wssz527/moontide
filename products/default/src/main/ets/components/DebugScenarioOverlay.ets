import {
  BreakpointState,
  FloatingSurfaceModifier,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  MaterialGate,
  MotionCurves,
  scaleChromeFontSize
} from '@kimi/core_design';
import {
  ConnectionHealthState,
  DataSourceProvider,
  getWorkspaceFocusStore,
  MockDebugScenario,
  MockScenarioDescriptor,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';

export type DebugScenarioOverlayMode = 'floating' | 'inline_trigger' | 'panel_only';

@ComponentV2
export struct DebugScenarioOverlay {
  @Param isOuterMini: boolean = false;
  @Param showCollapsedPill: boolean = true;
  @Param mode: DebugScenarioOverlayMode = 'floating';
  @Param panelTopMarginVp: number = 0;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private applyingScenario: boolean = false;

  private readonly scenarios: MockScenarioDescriptor[] =
    DataSourceProvider.getDemoDataSource().listAvailableScenarios();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private resolveHealthColor(health: ConnectionHealthState): string {
    const pal: KimiColorPalette = this.palette();
    if (health === ConnectionHealthState.HOST_SLEEPING) {
      return pal.warningAmber;
    }
    if (health === ConnectionHealthState.RECONNECTING || health === ConnectionHealthState.CONNECTING) {
      return pal.accentBlue;
    }
    if (health === ConnectionHealthState.DISCONNECTED ||
      health === ConnectionHealthState.AUTH_EXPIRED ||
      health === ConnectionHealthState.RATE_LIMITED) {
      return pal.dangerRed;
    }
    return pal.successGreen;
  }

  private togglePanel(expanded: boolean): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.focus.debugPanelExpanded = expanded;
    });
  }

  private async handleApplyScenario(scenario: MockDebugScenario): Promise<void> {
    // 真实远程模式下绝不允许通过调试台把连接切回 Mock 演示。
    if (this.applyingScenario || !this.focus.isDemoMode) {
      return;
    }
    this.applyingScenario = true;
    try {
      const demo = DataSourceProvider.resetToDemoDataSource();
      await demo.applyScenario(scenario);
    } finally {
      this.applyingScenario = false;
    }
  }

  private async handleResetDemo(): Promise<void> {
    if (this.applyingScenario || !this.focus.isDemoMode) {
      return;
    }
    this.applyingScenario = true;
    try {
      const demo = DataSourceProvider.resetToDemoDataSource();
      await demo.resetDemoState();
    } finally {
      this.applyingScenario = false;
    }
  }

  private handleHideOverlay(): void {
    this.focus.debugPanelExpanded = false;
    this.focus.debugOverlayVisible = false;
    this.prefs.mockDebugOverlayEnabled = false;
  }

  @Builder
  private renderPanelCard(topMargin: number, rightMargin: number): void {
    Column({ space: KimiSpacing.SM }) {
      Row({ space: KimiSpacing.XS }) {
        Column({ space: 2 }) {
          Text('真机 6 场景调试台')
            .fontSize(KimiTypography.TITLE_SM)
            .fontWeight(600)
            .fontColor(this.palette().textPrimary)
          Text(`${this.bp.shellFormFactor} · ${this.bp.breakpointLabel}`)
            .fontSize(KimiTypography.MICRO)
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button('收起')
          .fontSize(KimiTypography.MICRO)
          .fontColor(this.palette().textPrimary)
          .backgroundColor(this.palette().surfaceSubtle)
          .borderRadius(KimiRadius.PILL)
          .height(26)
          .onClick(() => {
            this.togglePanel(false);
          })
      }
      .width('100%')

      if (!this.focus.isDemoMode) {
        Text('当前处于真实远程模式，演示场景切换已隔离。需要体验演示数据时，请先在设备大厅进入示例演示电脑。')
          .fontSize(KimiTypography.MICRO)
          .fontColor(this.palette().textSecondary)
          .width('100%')
          .padding(KimiSpacing.SM)
          .borderRadius(KimiRadius.SM)
          .backgroundColor(this.palette().warningAmberSoft)
      }

      Scroll() {
        Column({ space: KimiSpacing.XS }) {
          ForEach(this.scenarios, (item: MockScenarioDescriptor) => {
            Row({ space: KimiSpacing.XS }) {
              Row()
                .width(7)
                .height(7)
                .borderRadius(4)
                .backgroundColor(this.resolveHealthColor(item.targetHealth))

              Column({ space: 2 }) {
                Text(item.label)
                  .fontSize(KimiTypography.CAPTION)
                  .fontWeight(this.focus.currentMockScenario === item.scenario
                    ? 600
                    : FontWeight.Medium)
                  .fontColor(this.palette().textPrimary)
                Text(item.summary)
                  .fontSize(KimiTypography.MICRO)
                  .fontColor(this.palette().textSecondary)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding(KimiSpacing.SM)
            .borderRadius(KimiRadius.SM)
            .backgroundColor(this.focus.currentMockScenario === item.scenario
              ? this.palette().accentBlueSoft
              : this.palette().surfaceSubtle)
            .onClick(() => {
              void this.handleApplyScenario(item.scenario);
            })
          }, (item: MockScenarioDescriptor) => item.scenario)
        }
        .width('100%')
      }
      .constraintSize({ maxHeight: this.isOuterMini ? 150 : (this.bp.heightVp < 700 ? 220 : 280) })
      .scrollBar(BarState.Off)
      .width('100%')

      Row({ space: KimiSpacing.XS }) {
        Button('重置演示')
          .fontSize(KimiTypography.MICRO)
          .fontColor(this.palette().primaryOnBrand)
          .backgroundColor(this.palette().primaryBrand)
          .borderRadius(KimiRadius.PILL)
          .height(28)
          .layoutWeight(1)
          .enabled(this.focus.isDemoMode)
          .opacity(this.focus.isDemoMode ? 1 : 0.4)
          .onClick(() => {
            void this.handleResetDemo();
          })

        Button('隐藏入口')
          .fontSize(KimiTypography.MICRO)
          .fontColor(this.palette().textSecondary)
          .backgroundColor(this.palette().surfaceSubtle)
          .borderRadius(KimiRadius.PILL)
          .height(28)
          .layoutWeight(1)
          .onClick(() => {
            this.handleHideOverlay();
          })
      }
      .width('100%')
    }
    .width(this.isOuterMini ? 286 : 300)
    .padding(KimiSpacing.MD)
    .margin({ top: topMargin, right: rightMargin })
    .attributeModifier(new FloatingSurfaceModifier(
      MaterialGate.parseTier(this.focus.materialTier),
      this.focus.isDarkTheme(),
      KimiRadius.LG,
      false
    ))
  }

  @Builder
  private renderInlineTrigger(): void {
    Button() {
      Row({ space: 5 }) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(4)
          .backgroundColor(this.resolveHealthColor(this.focus.connectionHealth))
        Text('6 场景')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.focus.debugPanelExpanded
            ? this.palette().accentBlue
            : this.palette().textPrimary)
      }
    }
    .height(32)
    .padding({ left: 10, right: 10 })
    .borderRadius(KimiRadius.PILL)
    .backgroundColor(this.focus.debugPanelExpanded
      ? this.palette().accentBlueSoft
      : this.palette().surfaceSubtle)
    .accessibilityText(this.focus.debugPanelExpanded ? '收起 6 场景调试台' : '打开 6 场景调试台')
    .onClick(() => {
      this.togglePanel(!this.focus.debugPanelExpanded);
    })
  }

  @Builder
  private renderFloatingPill(): void {
    Row({ space: 6 }) {
      Row()
        .width(8)
        .height(8)
        .borderRadius(4)
        .backgroundColor(this.resolveHealthColor(this.focus.connectionHealth))
      Text(this.isOuterMini ? '调试' : '6 场景调试')
        .fontSize(KimiTypography.MICRO)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().textPrimary)
    }
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .attributeModifier(new FloatingSurfaceModifier(
      MaterialGate.parseTier(this.focus.materialTier),
      this.focus.isDarkTheme(),
      KimiRadius.PILL,
      true
    ))
    .onClick(() => {
      this.togglePanel(true);
    })
  }

  build() {
    if (this.focus.debugOverlayVisible && this.focus.isDemoMode) {
      if (this.mode === 'inline_trigger') {
        this.renderInlineTrigger()
      } else if (this.mode === 'panel_only') {
        if (this.focus.debugPanelExpanded) {
          Stack({ alignContent: Alignment.TopEnd }) {
            Column()
              .width('100%')
              .height('100%')
              .backgroundColor(Color.Transparent)
              .onClick(() => {
                this.togglePanel(false);
              })

            this.renderPanelCard(this.panelTopMarginVp, KimiSpacing.MD)
          }
          .width('100%')
          .height('100%')
        }
      } else {
        Column() {
          if (this.focus.debugPanelExpanded) {
            this.renderPanelCard(0, 0)
          } else if (this.showCollapsedPill) {
            this.renderFloatingPill()
          }
        }
        .alignItems(HorizontalAlign.End)
      }
    }
  }
}
