import { AppStorageV2 } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';

export type WidthBreakpointKey = 'sm' | 'md' | 'lg' | 'xl';

export type HeightBreakpointKey = 'sm' | 'md' | 'lg';

export type ShellFormFactor = 'outer_mini' | 'phone_single' | 'split_dual' | 'split_triple';

export const BREAKPOINT_STATE_KEY: string = 'KimiBreakpointState';

@ObservedV2
export class BreakpointState {
  @Trace widthVp: number = 390;
  @Trace heightVp: number = 844;
  @Trace widthBp: WidthBreakpointKey = 'sm';
  @Trace heightBp: HeightBreakpointKey = 'lg';
  @Trace shellFormFactor: ShellFormFactor = 'phone_single';
  @Trace topSafeAreaVp: number = 38;
  @Trace bottomSafeAreaVp: number = 24;
  @Trace cornerInsetVp: number = 0;
  @Trace isCompactVerticalPhone: boolean = false;
  @Trace isSquareOuterScreen: boolean = false;
  @Trace isFloatingWindow: boolean = false;
  @Trace sdkApiVersion: number = deviceInfo.sdkApiVersion;

  get isWideSplitLayout(): boolean {
    return this.shellFormFactor === 'split_dual' || this.shellFormFactor === 'split_triple';
  }

  get isTripleColumn(): boolean {
    return this.shellFormFactor === 'split_triple';
  }

  get breakpointLabel(): string {
    return `${this.widthBp} x ${this.heightBp} (${Math.round(this.widthVp)}x${Math.round(this.heightVp)}vp)`;
  }
}

export function getBreakpointState(): BreakpointState {
  const connected = AppStorageV2.connect(
    BreakpointState,
    BREAKPOINT_STATE_KEY,
    () => new BreakpointState()
  );
  if (connected !== undefined) {
    return connected;
  }
  return new BreakpointState();
}
