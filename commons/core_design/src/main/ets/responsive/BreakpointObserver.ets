import {
  BreakpointState,
  getBreakpointState,
  HeightBreakpointKey,
  ShellFormFactor,
  WidthBreakpointKey
} from './BreakpointState';

export interface WindowMetricsInput {
  widthVp: number;
  heightVp: number;
  topSafeAreaVp?: number;
  bottomSafeAreaVp?: number;
  isFloatingWindow?: boolean;
}

export class BreakpointObserver {
  static classifyWidthBreakpoint(widthVp: number): WidthBreakpointKey {
    if (widthVp >= 1200) {
      return 'xl';
    }
    if (widthVp >= 840) {
      return 'lg';
    }
    if (widthVp >= 600) {
      return 'md';
    }
    return 'sm';
  }

  static classifyHeightBreakpoint(widthVp: number, heightVp: number): HeightBreakpointKey {
    if (widthVp <= 0) {
      return 'lg';
    }
    const aspectRatio: number = heightVp / widthVp;
    if (aspectRatio < 0.8) {
      return 'sm';
    }
    if (aspectRatio < 1.2) {
      return 'md';
    }
    return 'lg';
  }

  static resolveShellFormFactor(
    widthVp: number,
    heightVp: number,
    widthBp: WidthBreakpointKey,
    heightBp: HeightBreakpointKey,
    isFloatingWindow: boolean = false
  ): ShellFormFactor {
    const isTinySquare: boolean = !isFloatingWindow && widthVp <= 370 && heightVp <= 420;
    if (isTinySquare || (!isFloatingWindow && widthBp === 'sm' && heightBp === 'md' && heightVp <= 420)) {
      return 'outer_mini';
    }
    if (widthVp >= 1200 || widthBp === 'xl') {
      return 'split_triple';
    }
    if (widthVp >= 840 || widthBp === 'lg') {
      return 'split_dual';
    }
    return 'phone_single';
  }

  static updateWindowMetrics(metrics: WindowMetricsInput): BreakpointState {
    const state: BreakpointState = getBreakpointState();
    const safeWidth: number = Math.max(1, metrics.widthVp);
    const safeHeight: number = Math.max(1, metrics.heightVp);
    const nextFloating: boolean = metrics.isFloatingWindow !== undefined
      ? metrics.isFloatingWindow
      : state.isFloatingWindow;
    const widthBp: WidthBreakpointKey = BreakpointObserver.classifyWidthBreakpoint(safeWidth);
    const heightBp: HeightBreakpointKey = BreakpointObserver.classifyHeightBreakpoint(safeWidth, safeHeight);
    const shell: ShellFormFactor = BreakpointObserver.resolveShellFormFactor(
      safeWidth,
      safeHeight,
      widthBp,
      heightBp,
      nextFloating
    );

    state.widthVp = safeWidth;
    state.heightVp = safeHeight;
    state.widthBp = widthBp;
    state.heightBp = heightBp;
    state.shellFormFactor = shell;
    state.isSquareOuterScreen = shell === 'outer_mini';
    state.isCompactVerticalPhone = shell === 'phone_single' && safeHeight <= 700;
    state.cornerInsetVp = (shell === 'phone_single' && safeWidth >= 430 && safeHeight >= 700 && safeHeight <= 760)
      ? 16
      : 0;

    if (metrics.topSafeAreaVp !== undefined) {
      state.topSafeAreaVp = Math.max(0, metrics.topSafeAreaVp);
    }
    if (metrics.bottomSafeAreaVp !== undefined) {
      state.bottomSafeAreaVp = Math.max(0, metrics.bottomSafeAreaVp);
    }
    if (metrics.isFloatingWindow !== undefined) {
      state.isFloatingWindow = metrics.isFloatingWindow;
    }
    return state;
  }
}
