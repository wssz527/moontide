import { curves } from '@kit.ArkUI';

export class MotionCurves {
  static springMicro(): ICurve {
    return curves.springMotion(0.35, 0.86);
  }

  static springGesture(): ICurve {
    return curves.responsiveSpringMotion(0.28, 0.92);
  }

  static springHandSwitch(initialVelocity: number = 0): ICurve {
    return curves.interpolatingSpring(initialVelocity, 1, 228, 30);
  }

  static springSheet(): ICurve {
    return curves.springMotion(0.42, 0.88);
  }
}
