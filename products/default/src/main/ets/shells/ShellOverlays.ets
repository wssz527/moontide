import { MotionCurves } from '@kimi/core_design';
import { TurnItemState, WorkspaceFocusStore } from '@kimi/core_network';
import { ChatStreamController } from '@kimi/feat_chat';
import { SideChatBtwModal, SubagentDetailModal } from '@kimi/feat_workspace';
import { renderSideChatMarkdown } from '../components/SideChatMarkdownHost';

export interface ShellOverlaysOptions {
  focus: WorkspaceFocusStore;
  chatController: ChatStreamController;
  onCloseSideChat: () => void;
  onCloseSubagent: () => void;
}

@Builder
export function renderShellOverlays(options: ShellOverlaysOptions): void {
  if (options.focus.sideChatModalOpen) {
    SideChatBtwModal({
      currentModel: options.chatController.runtime.model,
      currentThinking: options.chatController.runtime.thinking,
      currentPermissionMode: options.chatController.runtime.permissionMode,
      renderItemMarkdown: (item: TurnItemState): void => {
        renderSideChatMarkdown(item);
      },
      onClose: () => {
        options.onCloseSideChat();
      }
    })
      .transition(
        TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
          .animation({ curve: MotionCurves.springSheet() })
      )
  }

  if (options.focus.subagentModalOpen) {
    SubagentDetailModal({
      onClose: () => {
        options.onCloseSubagent();
      }
    })
      .transition(
        TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
          .animation({ curve: MotionCurves.springSheet() })
      )
  }
}
