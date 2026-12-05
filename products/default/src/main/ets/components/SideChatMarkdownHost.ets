import { KimiTypography } from '@kimi/core_design';
import { getWorkspaceFocusStore, TurnItemState, WorkspaceFocusStore } from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { RichMarkdownContent } from '@kimi/feat_chat';
import { sideChatItemMarkdownText } from '@kimi/feat_workspace';

@ComponentV2
export struct SideChatMarkdownHost {
  @Require @Param item: TurnItemState;
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private resolvedText(): string {
    const cleaned: string = sideChatItemMarkdownText(this.item);
    return cleaned.length > 0 ? cleaned : (this.item.status === 'running' ? '…' : '（空内容）');
  }

  build() {
    RichMarkdownContent({
      text: this.resolvedText(),
      contentKey: `${this.item.itemId}-${this.item.status}-${this.prefs.appFontScale}`,
      isDark: this.focus.isDarkTheme(),
      focus: this.focus,
      sessionId: this.focus.activeSessionId,
      hostId: this.focus.activeHostId,
      sourceLabel: '侧边提问',
      selectable: this.item.status !== 'running',
      bodyFontSize: this.item.type === 'reasoning' ? KimiTypography.CAPTION : KimiTypography.BODY,
      bodyLineHeight: this.item.type === 'reasoning' ? 20 : 22,
      blockSpacing: 8,
      compactHeadings: true,
      mutedTone: this.item.type === 'reasoning',
      showBlockActions: false
    })
  }
}

@Builder
export function renderSideChatMarkdown(item: TurnItemState): void {
  SideChatMarkdownHost({ item: item })
}
