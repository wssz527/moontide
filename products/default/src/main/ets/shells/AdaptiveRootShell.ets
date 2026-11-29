import { ConfigurationConstant } from '@kit.AbilityKit';
import {
  DualEdgeFlowLightWithMaskParam,
  HdsSceneController,
  HdsSceneType,
  HdsVisualComponent
} from '@kit.UIDesignKit';
import {
  BreakpointState,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  MaterialGate,
  MotionCurves
} from '@kimi/core_design';
import { getWorkspaceFocusStore, RelayRegion, WorkspaceFocusStore } from '@kimi/core_network';
import { getSharedChatStreamController } from '@kimi/feat_chat';
import { RelayWebLoginSheet } from '@kimi/feat_devices';
import { DebugScenarioOverlay } from '../components/DebugScenarioOverlay';
import { PrivacyConsentModal } from '../components/PrivacyConsentModal';
import { SmartUiSandboxSheet } from '../components/SmartUiSandboxSheet';
import { privacyConsentBridge } from '../services/PrivacyConsentBridge';
import { OuterMiniShell } from './OuterMiniShell';
import { PhoneSingleShell } from './PhoneSingleShell';
import { syncWindowSystemBarTheme } from './ShellControls';
import { SplitBenchShell } from './SplitBenchShell';

@ComponentV2
export struct AdaptiveRootShell {
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();

  private readonly useHdsVisual: boolean = MaterialGate.isHdsVisualSupported();
  private readonly flowLightController: HdsSceneController = new HdsSceneController();
  private flowLightMounted: boolean = false;
  private flowLightRunning: boolean = false;
  private suppressFinishRestart: boolean = false;
  private flowLightRestartTimer: number = -1;

  aboutToAppear(): void {
    this.onChatSourceChanged();
    this.syncApplicationColorMode();
    this.syncSystemBarColor();
    this.configureFlowLight();
  }

  aboutToDisappear(): void {
    this.clearFlowLightTimer();
    this.flowLightMounted = false;
    this.stopFlowLight();
  }

  private clearFlowLightTimer(): void {
    if (this.flowLightRestartTimer >= 0) {
      clearTimeout(this.flowLightRestartTimer);
      this.flowLightRestartTimer = -1;
    }
  }

  private stopFlowLight(): void {
    if (!this.useHdsVisual) {
      return;
    }
    this.suppressFinishRestart = true;
    this.flowLightRunning = false;
    try {
      this.flowLightController.stop();
    } catch (_err) {
    } finally {
      this.suppressFinishRestart = false;
    }
  }

  private shouldShowFlowLight(): boolean {
    return this.focus.privacyConsentAccepted && this.useHdsVisual && this.focus.edgeFlowLightEnabled &&
      !this.bp.isFloatingWindow && (this.focus.liveStreamActive || this.focus.hasRunningSession);
  }

  private startFlowLight(): void {
    if (!this.flowLightMounted || !this.shouldShowFlowLight() || this.flowLightRunning) {
      return;
    }
    try {
      this.configureFlowLight();
      this.flowLightRunning = true;
      this.flowLightController.start();
    } catch (_err) {
      this.flowLightRunning = false;
    }
  }

  private scheduleFlowLightStart(delayMs: number = 32): void {
    this.clearFlowLightTimer();
    if (!this.shouldShowFlowLight()) {
      return;
    }
    this.flowLightRestartTimer = setTimeout(() => {
      this.flowLightRestartTimer = -1;
      this.startFlowLight();
    }, delayMs);
  }

  private handleFlowLightFinished(): void {
    this.flowLightRunning = false;
    if (this.suppressFinishRestart) {
      return;
    }
    if (this.flowLightMounted && this.shouldShowFlowLight()) {
      this.scheduleFlowLightStart(60);
    }
  }

  @Monitor('focus.colorModePreference', 'focus.systemIsDark')
  onThemePreferenceChanged(): void {
    this.syncApplicationColorMode();
    this.syncSystemBarColor();
    this.configureFlowLight();
  }

  @Monitor('focus.privacyConsentAccepted', 'focus.activeDataSourceMode', 'focus.activeRelayRegion',
    'focus.activeLocalOrigin', 'focus.remoteAccessState', 'focus.activeDeviceId', 'focus.lastScenarioEventSeq')
  onChatSourceChanged(): void {
    if (this.focus.privacyConsentAccepted) {
      getSharedChatStreamController().syncSourceScope();
    }
  }

  @Monitor('focus.privacyRevokeRequestSeq')
  onPrivacyRevokeRequested(): void {
    if (this.focus.privacyConsentAccepted) {
      void privacyConsentBridge.revoke();
    }
  }

  @Monitor('bp.widthVp', 'bp.heightVp')
  onViewportMetricsChanged(): void {
    if (this.flowLightMounted && this.shouldShowFlowLight() && !this.flowLightRunning) {
      this.scheduleFlowLightStart(60);
    }
  }

  private syncApplicationColorMode(): void {
    try {
      const hostCtx = this.getUIContext().getHostContext();
      if (hostCtx === undefined) {
        return;
      }
      const appCtx = hostCtx.getApplicationContext();
      if (this.focus.colorModePreference === 'dark') {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      } else if (this.focus.colorModePreference === 'light') {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      } else {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
      }
    } catch (_err) {
    }
  }

  @Monitor('focus.edgeFlowLightEnabled', 'focus.liveStreamActive', 'focus.hasRunningSession', 'bp.isFloatingWindow')
  onFlowLightStateChanged(): void {
    if (this.shouldShowFlowLight()) {
      if (this.flowLightMounted && !this.flowLightRunning) {
        this.scheduleFlowLightStart(32);
      }
    } else {
      this.clearFlowLightTimer();
      this.stopFlowLight();
    }
  }

  private configureFlowLight(): void {
    if (!this.useHdsVisual) {
      return;
    }
    try {
      const accent: string = this.focus.isDarkTheme() ? '#389BFF' : '#1783FF';
      const secondary: string = this.focus.isDarkTheme() ? '#66B3FF' : '#4DA3FF';
      const params: DualEdgeFlowLightWithMaskParam = {
        backgroundMaskColors: [Color.Transparent, Color.Transparent],
        firstEdgeFlowLight: {
          startPos: 0.0,
          endPos: 0.5,
          color: accent
        },
        secondEdgeFlowLight: {
          startPos: 0.0,
          endPos: -0.5,
          color: secondary
        }
      };
      this.flowLightController.setSceneParams(params);
    } catch (_err) {
    }
  }

  private syncSystemBarColor(): void {
    syncWindowSystemBarTheme(this.getUIContext(), this.focus.isDarkTheme());
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  // 登录区域优先取本次请求的区域，取消登录后回到当前连接区域，跨区配对也打开正确节点。
  private authLoginRegion(): RelayRegion {
    const pending: string = this.focus.pendingAuthLoginRegion;
    if (pending === 'global' || pending === 'mainland-cn') {
      return pending;
    }
    return this.focus.activeRelayRegion === 'global' ? 'global' : 'mainland-cn';
  }

  @Builder
  private renderAuthLoginContent(): void {
    RelayWebLoginSheet({
      region: this.authLoginRegion(),
      onClose: () => {
        this.focus.closeAuthLoginSheet();
      },
      onConnected: () => {
        this.focus.connectionHealthReason = '';
      }
    })
  }

  private authSheetHeight(): number {
    const ratio: number = this.bp.isWideSplitLayout ? 0.82 : 0.88;
    return Math.min(660, Math.max(480, Math.round(this.bp.heightVp * ratio)));
  }

  @Builder
  private authorizedShell(): void {
    Stack({
      alignContent: Alignment.TopEnd
    }) {
      if (this.bp.shellFormFactor === 'outer_mini') {
        OuterMiniShell()
      } else if (this.bp.isWideSplitLayout) {
        SplitBenchShell()
      } else {
        PhoneSingleShell()
      }

      if (this.shouldShowFlowLight()) {
        HdsVisualComponent()
          .scene(
            HdsSceneType.DUAL_EDGE_FLOW_LIGHT_WITH_BACKGROUND_MASK,
            this.flowLightController,
            () => {
              this.handleFlowLightFinished();
            }
          )
          .width('100%')
          .height('100%')
          .opacity(this.focus.liveStreamActive ? 0.72 : 0.42)
          .enabled(false)
          .responseRegion({ x: 0, y: 0, width: 0, height: 0 })
          .hitTestBehavior(HitTestMode.None)
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
          .onAppear(() => {
            this.flowLightMounted = true;
            this.scheduleFlowLightStart(32);
          })
          .onDisAppear(() => {
            this.flowLightMounted = false;
            this.clearFlowLightTimer();
            this.stopFlowLight();
          })
      }

      if (this.focus.debugOverlayVisible && this.focus.isDemoMode) {
        DebugScenarioOverlay({
          isOuterMini: this.bp.isSquareOuterScreen,
          showCollapsedPill: true
        })
          .margin({
            right: this.bp.isSquareOuterScreen ? 8 : Math.max(12, this.bp.cornerInsetVp / 2),
            top: this.bp.isSquareOuterScreen
              ? 8
              : (this.bp.topSafeAreaVp + (this.bp.isCompactVerticalPhone ? 54 : 60))
          })
      }

      if (this.focus.smartUiPreviewRequestSeq > 0 && this.focus.smartUiPreviewKind.length > 0) {
        SmartUiSandboxSheet()
          .transition(
            TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
              .animation({ curve: MotionCurves.springSheet() })
          )
      }
    }
    .width('100%')
    .height('100%')
    .transition(TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }), TransitionEffect.IDENTITY
    ))
    .bindSheet(this.focus.authLoginSheetOpen, this.renderAuthLoginContent(), {
      height: this.authSheetHeight(),
      preferType: this.bp.isWideSplitLayout ? SheetType.CENTER : SheetType.BOTTOM,
      dragBar: !this.bp.isWideSplitLayout,
      showClose: false,
      enableOutsideInteractive: false,
      onDisappear: () => {
        this.focus.closeAuthLoginSheet();
      }
    })
  }

  build() {
    Stack() {
      if (this.focus.privacyConsentAccepted) {
        this.authorizedShell();
      } else if (this.focus.privacyConsentCheckReady) {
        PrivacyConsentModal({ isDark: this.focus.isDarkTheme() })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
