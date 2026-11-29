import { BreakpointOptions, ContainerReader } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { WidthBreakpointKey } from './BreakpointState';

@ObservedV2
export class ContainerMetrics {
  @Trace widthVp: number = 360;
  @Trace heightVp: number = 640;
  @Trace panelBp: WidthBreakpointKey = 'sm';
  @Trace usesNativeContainerReader: boolean = false;

  get isCompactPanel(): boolean {
    return this.widthVp < 420;
  }

  get isSplitCapablePanel(): boolean {
    return this.widthVp >= 600;
  }
}

export class ContainerReaderGate {
  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.ArkUI.ArkUI.Full') &&
        deviceInfo.apiAvailable('26.0.0');
    } catch (_err) {
      return false;
    }
  }

  static classifyPanelWidth(widthVp: number): WidthBreakpointKey {
    if (widthVp >= 900) {
      return 'xl';
    }
    if (widthVp >= 600) {
      return 'lg';
    }
    if (widthVp >= 420) {
      return 'md';
    }
    return 'sm';
  }
}

@ComponentV2
export struct ContainerBreakpointReader {
  @Param widthThresholds: Array<number> = [420, 600, 900];
  @Param heightThresholds: Array<number> = [480, 720];
  @Param onMetricsChange?: (metrics: ContainerMetrics) => void = undefined;
  @BuilderParam content: (metrics: ContainerMetrics) => void;

  @Local private metrics: ContainerMetrics = new ContainerMetrics();
  @Local private nativeSize: Size = { width: 360, height: 640 };
  @Local private nativeWidthBp: WidthBreakpoint = WidthBreakpoint.WIDTH_SM;
  @Local private nativeHeightBp: HeightBreakpoint = HeightBreakpoint.HEIGHT_LG;

  private readonly useNativeReader: boolean = ContainerReaderGate.isSupported();

  aboutToAppear(): void {
    this.metrics.usesNativeContainerReader = this.useNativeReader;
  }

  @Monitor('nativeSize')
  onNativeSizeChanged(): void {
    this.applyMeasuredDimensions(this.nativeSize.width, this.nativeSize.height);
  }

  private applyMeasuredDimensions(widthVp: number, heightVp: number): void {
    if (widthVp <= 0 || heightVp <= 0) {
      return;
    }
    const nextBp: WidthBreakpointKey = ContainerReaderGate.classifyPanelWidth(widthVp);
    const changed: boolean = Math.abs(this.metrics.widthVp - widthVp) >= 1 ||
      Math.abs(this.metrics.heightVp - heightVp) >= 1 ||
      this.metrics.panelBp !== nextBp;
    if (!changed) {
      return;
    }
    this.metrics.widthVp = widthVp;
    this.metrics.heightVp = heightVp;
    this.metrics.panelBp = nextBp;
    if (this.onMetricsChange !== undefined) {
      this.onMetricsChange(this.metrics);
    }
  }

  private buildBreakpointOptions(): BreakpointOptions {
    return {
      width: this.widthThresholds,
      height: this.heightThresholds
    };
  }

  build() {
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (canIUse('SystemCapability.ArkUI.ArkUI.Full')) {
        ContainerReader({
          size: this.nativeSize!!,
          widthBreakpoint: this.nativeWidthBp!!,
          heightBreakpoint: this.nativeHeightBp!!
        }) {
          this.content(this.metrics)
        }
        .breakpointConfig(this.buildBreakpointOptions())
        .width('100%')
        .height('100%')
        .onAreaChange((_oldValue: Area, newValue: Area) => {
          const w: number = typeof newValue.width === 'number' ? newValue.width : 0;
          const h: number = typeof newValue.height === 'number' ? newValue.height : 0;
          this.applyMeasuredDimensions(w, h);
        })
      } else {
        Stack() {
          this.content(this.metrics)
        }
        .width('100%')
        .height('100%')
        .onAreaChange((_oldValue: Area, newValue: Area) => {
          const w: number = typeof newValue.width === 'number' ? newValue.width : 0;
          const h: number = typeof newValue.height === 'number' ? newValue.height : 0;
          this.applyMeasuredDimensions(w, h);
        })
      }
    } else {
      Stack() {
        this.content(this.metrics)
      }
      .width('100%')
      .height('100%')
      .onAreaChange((_oldValue: Area, newValue: Area) => {
        const w: number = typeof newValue.width === 'number' ? newValue.width : 0;
        const h: number = typeof newValue.height === 'number' ? newValue.height : 0;
        this.applyMeasuredDimensions(w, h);
      })
    }
  }
}
