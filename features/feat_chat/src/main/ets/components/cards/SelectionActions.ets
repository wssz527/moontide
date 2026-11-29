import {
  SelectionContainerController,
  SelectionContainerEditMenuOptions
} from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { WorkspaceFocusStore } from '@kimi/core_network';

export type SelectionActionKind = 'quote' | 'side_chat';

export const SELECTION_MENU_QUOTE_ID: string = 'kimi.chat.quote';
export const SELECTION_MENU_SIDE_CHAT_ID: string = 'kimi.chat.side_chat';
export const SELECTION_MENU_QUOTE_LABEL: string = '引用到对话';
export const SELECTION_MENU_SIDE_CHAT_LABEL: string = '侧边提问';

export function canUseSelectionContainer(): boolean {
  try {
    return canIUse('SystemCapability.ArkUI.ArkUI.Full') &&
      deviceInfo.sdkApiVersion >= 26 &&
      deviceInfo.apiAvailable('26.0.0');
  } catch (_err) {
    return false;
  }
}

export function createSelectionContainerController(): SelectionContainerController | undefined {
  try {
    if (canIUse('SystemCapability.ArkUI.ArkUI.Full') &&
      deviceInfo.sdkApiVersion >= 26 &&
      deviceInfo.apiAvailable('26.0.0')) {
      return new SelectionContainerController();
    }
  } catch (_err) {
  }
  return undefined;
}

export function selectionActionNotice(kind: SelectionActionKind): string {
  return kind === 'quote' ? '已引用所选片段' : '已带到侧边提问';
}

export class SelectionSource {
  readonly sessionId: string;
  readonly rowKey: string;
  readonly turnNumber: number;
  readonly filePath: string;
  readonly isUserPrompt: boolean;

  constructor(sessionId: string, rowKey: string, turnNumber: number, filePath: string, isUserPrompt: boolean) {
    this.sessionId = sessionId;
    this.rowKey = rowKey;
    this.turnNumber = turnNumber;
    this.filePath = filePath;
    this.isUserPrompt = isUserPrompt;
  }

  get label(): string {
    if (this.filePath.length > 0) {
      return this.filePath;
    }
    if (this.turnNumber > 0) {
      return this.isUserPrompt ? `第 ${this.turnNumber} 轮 · 我的消息` : `第 ${this.turnNumber} 轮 · 助手回复`;
    }
    return this.isUserPrompt ? '对话消息' : '助手回复';
  }
}

export function sliceSelectedText(fullText: string, start: number, end: number): string {
  if (fullText.length === 0) {
    return '';
  }
  const from: number = start < 0 ? 0 : (start > fullText.length ? fullText.length : start);
  const to: number = end < 0 ? fullText.length : (end > fullText.length ? fullText.length : end);
  if (to <= from) {
    return '';
  }
  return fullText.substring(from, to).trim();
}

export function applySelectionAction(
  focus: WorkspaceFocusStore,
  kind: SelectionActionKind,
  selectedText: string,
  source: string
): void {
  if (selectedText.length === 0) {
    return;
  }
  if (kind === 'quote') {
    focus.quoteTextToChat(selectedText, source);
    return;
  }
  focus.openSideChatWithQuote(selectedText, source);
}

function prependSelectionMenuItems(menuItems: Array<TextMenuItem>): Array<TextMenuItem> {
  const quote: TextMenuItem = {
    content: SELECTION_MENU_QUOTE_LABEL,
    id: TextMenuItemId.of(SELECTION_MENU_QUOTE_ID)
  };
  const sideChat: TextMenuItem = {
    content: SELECTION_MENU_SIDE_CHAT_LABEL,
    id: TextMenuItemId.of(SELECTION_MENU_SIDE_CHAT_ID)
  };
  return [quote, sideChat].concat(menuItems);
}

export function buildSelectionEditMenu(
  nodeText: string,
  controller: TextController,
  focus: WorkspaceFocusStore,
  sourceLabel: string,
  onCompleted?: (kind: SelectionActionKind) => void
): EditMenuOptions {
  return {
    onCreateMenu: (menuItems: Array<TextMenuItem>): Array<TextMenuItem> => {
      return prependSelectionMenuItems(menuItems);
    },
    onMenuItemClick: (menuItem: TextMenuItem, range: TextRange): boolean => {
      const selected: string = sliceSelectedText(nodeText, range.start ?? 0, range.end ?? nodeText.length);
      if (selected.length === 0) {
        return false;
      }
      if (menuItem.id.equals(TextMenuItemId.of(SELECTION_MENU_QUOTE_ID))) {
        applySelectionAction(focus, 'quote', selected, sourceLabel);
        try {
          controller.closeSelectionMenu();
          controller.setTextSelection(0, 0);
        } catch (_err) {
        }
        if (onCompleted !== undefined) {
          onCompleted('quote');
        }
        return true;
      }
      if (menuItem.id.equals(TextMenuItemId.of(SELECTION_MENU_SIDE_CHAT_ID))) {
        applySelectionAction(focus, 'side_chat', selected, sourceLabel);
        try {
          controller.closeSelectionMenu();
          controller.setTextSelection(0, 0);
        } catch (_err) {
        }
        if (onCompleted !== undefined) {
          onCompleted('side_chat');
        }
        return true;
      }
      return false;
    }
  };
}

export function buildContainerSelectionEditMenu(
  controller: SelectionContainerController,
  focus: WorkspaceFocusStore,
  sourceLabel: string,
  onCompleted?: (kind: SelectionActionKind) => void
): SelectionContainerEditMenuOptions {
  return {
    onCreateMenu: (menuItems: Array<TextMenuItem>): Array<TextMenuItem> => {
      return prependSelectionMenuItems(menuItems);
    },
    onMenuItemClick: (menuItem: TextMenuItem, selectedValue: string): boolean => {
      const selected: string = selectedValue.trim();
      if (selected.length === 0) {
        return false;
      }
      if (menuItem.id.equals(TextMenuItemId.of(SELECTION_MENU_QUOTE_ID))) {
        applySelectionAction(focus, 'quote', selected, sourceLabel);
        try {
          if (deviceInfo.apiAvailable('26.0.0')) {
            controller.clearTextSelection();
          }
        } catch (_err) {
        }
        if (onCompleted !== undefined) {
          onCompleted('quote');
        }
        return true;
      }
      if (menuItem.id.equals(TextMenuItemId.of(SELECTION_MENU_SIDE_CHAT_ID))) {
        applySelectionAction(focus, 'side_chat', selected, sourceLabel);
        try {
          if (deviceInfo.apiAvailable('26.0.0')) {
            controller.clearTextSelection();
          }
        } catch (_err) {
        }
        if (onCompleted !== undefined) {
          onCompleted('side_chat');
        }
        return true;
      }
      return false;
    }
  };
}
