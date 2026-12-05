import { SymbolGlyphModifier, UIContext } from '@kit.ArkUI';
import {
  getKimiPalette,
  KimiRadius,
  KimiTypography,
  scaleChromeFontSize
} from '@kimi/core_design';
import { ConnectionHealthState, WorkspaceFocusStore } from '@kimi/core_network';
import { AppPreferencesStore } from '@kimi/core_storage';
import { shellSessionTitle } from './ShellControls';
import { resolveSideChatDotColor, resolveSubagentMenuLabel, ShellRuntime } from './ShellRuntime';
import { runSessionMenuAction } from './ShellSessionActions';

export interface ShellSessionTitleOptions {
  focus: WorkspaceFocusStore;
  prefs: AppPreferencesStore;
  onOpenInfo: () => void;
}

export interface ShellTopMoreMenuOptions {
  ui: UIContext;
  focus: WorkspaceFocusStore;
  prefs: AppPreferencesStore;
  runtime: ShellRuntime;
  menuWidth: number;
  showSideChatItem: boolean;
  onOpenSessionInfo: () => void;
}

function resolveSideChatMenuEndIcon(focus: WorkspaceFocusStore): SymbolGlyphModifier | undefined {
  const dotColor: string | undefined = resolveSideChatDotColor(focus, getKimiPalette(focus.isDarkTheme()));
  if (dotColor === undefined) {
    return undefined;
  }
  return new SymbolGlyphModifier($r('sys.symbol.circle_fill'))
    .fontSize(8)
    .fontColor([dotColor]);
}

@Builder
export function buildShellSessionTitleRow(options: ShellSessionTitleOptions): void {
  Row() {
    Row({ space: 5 }) {
      if (options.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(4)
          .backgroundColor(getKimiPalette(options.focus.isDarkTheme()).warningAmber)
          .flexShrink(0)
      }
      Text(shellSessionTitle(options.focus))
        .fontSize(scaleChromeFontSize(KimiTypography.TITLE_SM, options.prefs.appFontScale))
        .fontWeight(600)
        .fontColor(getKimiPalette(options.focus.isDarkTheme()).textPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ minWidth: 0 })
        .flexShrink(1)

      if (options.focus.activeSessionId.length > 0) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(11)
          .fontColor([getKimiPalette(options.focus.isDarkTheme()).textTertiary])
          .flexShrink(0)
      }
    }
    .constraintSize({ minHeight: 36, maxWidth: '100%' })
    .padding({ left: 2, right: 6 })
    .borderRadius(KimiRadius.XS)
    .alignItems(VerticalAlign.Center)
    .enabled(options.focus.activeSessionId.length > 0)
    .accessibilityText(options.focus.activeSessionId.length > 0 ? '查看会话信息与上下文' : '未选择会话')
    .onClick(() => {
      options.onOpenInfo();
    })
  }
  .layoutWeight(1)
  .alignItems(VerticalAlign.Center)
  .justifyContent(FlexAlign.Start)
}

@Builder
export function buildShellTopMoreMenu(options: ShellTopMoreMenuOptions): void {
  Menu() {
    if (options.showSideChatItem) {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.message_on_message')).fontSize(16),
        content: '侧边提问',
        symbolEndIcon: resolveSideChatMenuEndIcon(options.focus)
      })
        .enabled(options.focus.activeSessionId.length > 0)
        .onClick(() => {
          options.runtime.openSideChat(options.ui, options.focus);
        })
    }
    MenuItem({
      symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.person_2')).fontSize(16),
      content: resolveSubagentMenuLabel(options.focus)
    })
      .enabled(options.focus.activeSessionId.length > 0 && options.focus.activeSessionSubagentCount > 0)
      .onClick(() => {
        options.runtime.openPrimarySubagent(options.ui, options.focus);
      })
    MenuItem({
      symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.info_circle')).fontSize(16),
      content: '会话详情'
    })
      .enabled(options.focus.activeSessionId.length > 0)
      .onClick(() => {
        options.onOpenSessionInfo();
      })
    MenuItem({
      symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.arrow_triangle_divide')).fontSize(16),
      content: '分叉会话'
    })
      .enabled(options.focus.activeSessionId.length > 0)
      .onClick(() => {
        void runSessionMenuAction(options.ui, options.focus, 'fork');
      })
    MenuItem({
      symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.doc_text')).fontSize(16),
      content: '导出记录'
    })
      .enabled(options.focus.activeSessionId.length > 0)
      .onClick(() => {
        void runSessionMenuAction(options.ui, options.focus, 'export');
      })
  }
  .font({
    size: scaleChromeFontSize(KimiTypography.BODY, options.prefs.appFontScale),
    weight: FontWeight.Regular
  })
  .width(options.menuWidth)
}
