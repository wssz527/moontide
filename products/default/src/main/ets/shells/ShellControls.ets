import { ConfigurationConstant } from '@kit.AbilityKit';
import { UIContext, window } from '@kit.ArkUI';
import { inputMethod } from '@kit.IMEKit';
import { WorkspaceFocusStore } from '@kimi/core_network';

export function resolveExplicitSystemIsDark(mode?: ConfigurationConstant.ColorMode): boolean | undefined {
  if (mode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) {
    return true;
  }
  if (mode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
    return false;
  }
  return undefined;
}

export function buildSystemBarProperties(isDark: boolean): window.SystemBarProperties {
  const contentColor: string = isDark ? '#E8FFFFFF' : '#E6000000';
  return {
    statusBarColor: '#00000000',
    statusBarContentColor: contentColor,
    isStatusBarLightIcon: isDark,
    navigationBarColor: '#00000000',
    navigationBarContentColor: contentColor,
    isNavigationBarLightIcon: isDark
  };
}

export function applySystemBarTheme(mainWin: window.Window, isDark: boolean): void {
  try {
    if (canIUse('SystemCapability.WindowManager.WindowManager.Core')) {
      void mainWin.setWindowSystemBarProperties(buildSystemBarProperties(isDark));
    }
  } catch (_err) {
  }
  try {
    if (canIUse('SystemCapability.WindowManager.WindowManager.Core')) {
      mainWin.setWindowBackgroundColor(isDark ? '#FF121212' : '#FFFFFFFF');
    }
  } catch (_err) {
  }
  try {
    if (canIUse('SystemCapability.Window.SessionManager')) {
      mainWin.setDecorButtonStyle({
        colorMode: isDark
          ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
          : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
      });
    }
  } catch (_err) {
  }
}

export function syncWindowSystemBarTheme(ui: UIContext, isDark: boolean): void {
  try {
    const hostCtx = ui.getHostContext();
    if (hostCtx === undefined) {
      return;
    }
    void window.getLastWindow(hostCtx).then((win: window.Window): void => {
      applySystemBarTheme(win, isDark);
    }).catch((): void => {
    });
  } catch (_err) {
  }
}

export function dismissDrawerKeyboard(ui: UIContext): void {
  try {
    void inputMethod.getController().stopInputSession().catch((): void => {});
  } catch (_error) {
  }
  try {
    ui.getFocusController().clearFocus();
  } catch (_error) {
  }
}

export function shellSessionTitle(focus: WorkspaceFocusStore): string {
  if (focus.activeSessionId.length === 0) {
    return '未选择会话';
  }
  const trimmed: string = focus.activeSessionTitle.trim();
  const cleaned: string = trimmed.replace(/^(?:\[redacted\]\s*)+/i, '').trim();
  return cleaned || trimmed || '未命名会话';
}
