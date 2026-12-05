import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PromptAction, UIContext } from '@kit.ArkUI';
import {
  AgentTurnsPage,
  ConversationTurnState,
  DataSourceProvider,
  RemoteSourceSnapshot,
  SessionSummary,
  TurnItemState,
  TurnItemType,
  TurnKind,
  TurnStatus,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { DocumentSaveResult, saveBytesWithSystemPicker } from '@kimi/core_storage';

export type SessionMenuAction = 'fork' | 'export';

interface DemoExportItem {
  itemId: string;
  type: TurnItemType;
  text: string;
  tool: string;
  input: string;
  output: string;
  note: string;
  error: string;
}

interface DemoExportTurn {
  turnId: string;
  turnNumber?: number;
  kind: TurnKind;
  status: TurnStatus;
  startedAt: string;
  endedAt: string;
  items: DemoExportItem[];
}

interface DemoExportTranscript {
  sessionId: string;
  turns: DemoExportTurn[];
}

function demoTranscriptBytes(sessionId: string, transcript: AgentTurnsPage): ArrayBuffer {
  const record: DemoExportTranscript = {
    sessionId: sessionId,
    turns: transcript.turns.map((turn: ConversationTurnState): DemoExportTurn => ({
      turnId: turn.turnId,
      turnNumber: turn.turnNumber,
      kind: turn.kind,
      status: turn.status,
      startedAt: turn.startedAt,
      endedAt: turn.endedAt,
      items: turn.items.map((item: TurnItemState): DemoExportItem => ({
        itemId: item.itemId,
        type: item.type,
        text: item.text || item.compactionSummary || item.notificationBody,
        tool: item.toolName,
        input: item.inputText,
        output: item.output,
        note: item.note,
        error: item.error
      }))
    }))
  };
  const encoded: Uint8Array = new util.TextEncoder().encodeInto(JSON.stringify(record, undefined, 2));
  const content: ArrayBuffer = new ArrayBuffer(encoded.byteLength);
  new Uint8Array(content).set(encoded);
  return content;
}

function showSessionMenuToast(prompt: PromptAction, message: string): void {
  try {
    prompt.showToast({ message: message });
  } catch (err) {
    hilog.warn(0x0000, 'KimiSessionMenu', 'Toast failed: %{public}d', (err as BusinessError).code);
  }
}

let sessionMenuBusy: boolean = false;

export async function runSessionMenuAction(ui: UIContext, focus: WorkspaceFocusStore,
  action: SessionMenuAction): Promise<void> {
  const sessionId: string = focus.activeSessionId;
  if (sessionMenuBusy || sessionId.length === 0) {
    return;
  }
  const hostId: string = focus.activeHostId;
  const workspaceId: string = focus.activeWorkspaceId;
  const workspaceName: string = focus.activeWorkspaceName;
  const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(sessionId, hostId);
  const prompt = ui.getPromptAction();
  sessionMenuBusy = true;
  try {
    if (action === 'fork') {
      const created: SessionSummary = await source.source.forkSession(sessionId, undefined, source.hostId);
      if (DataSourceProvider.isRemoteSourceCurrent(source)) {
        focus.selectSession(workspaceId, workspaceName, created.id, created.title, hostId);
        showSessionMenuToast(prompt, '已分叉会话并切换');
      } else {
        showSessionMenuToast(prompt, '已分叉会话');
      }
      return;
    }

    const context = ui.getHostContext();
    if (context === undefined) {
      return;
    }
    const isDemo: boolean = source.mode === 'mock_demo';
    let content: ArrayBuffer;
    if (isDemo) {
      const transcript: AgentTurnsPage = await source.source.listAgentTurns(sessionId, 'main', undefined, undefined,
        source.hostId);
      content = demoTranscriptBytes(sessionId, transcript);
    } else {
      content = await source.source.exportSessionArchive(sessionId, undefined, source.hostId);
    }
    const safeId: string = sessionId.replace(/[^a-zA-Z0-9_-]/g, '_');
    const name: string = `kimi-session-${safeId}.${isDemo ? 'json' : 'zip'}`;
    const result: DocumentSaveResult = await saveBytesWithSystemPicker(context, name, content);
    if (result.status === 'saved') {
      showSessionMenuToast(prompt, '已保存会话记录');
    } else if (result.status === 'failed') {
      showSessionMenuToast(prompt, result.failure === 'write'
        ? '会话记录未完整写入，请重试' : '无法打开保存面板，请重试');
    }
  } catch (_err) {
    showSessionMenuToast(prompt, action === 'fork' ? '无法分叉会话，请确认电脑在线' : '无法导出会话记录，请重试');
  } finally {
    sessionMenuBusy = false;
  }
}
