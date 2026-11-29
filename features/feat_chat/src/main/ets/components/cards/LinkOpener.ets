import { common } from '@kit.AbilityKit';
import { WorkspaceFocusStore, chatMarkdownFilePath } from '@kimi/core_network';
import { chatWorkspaceFilePath } from '../../models/ChatTextSegments';

export type LinkOpenOutcome = 'opened' | 'no_context' | 'failed';

export function asAbilityContext(context: Context | undefined): common.UIAbilityContext | undefined {
  if (context === undefined) {
    return undefined;
  }
  return context as common.UIAbilityContext;
}

// Links returned by the remote agent are handed to the platform link handler. `openLink` is the
// documented UIAbilityContext entry point; when no ability context or no handler exists the caller
// must surface an explicit failure instead of pretending the page opened.
export async function openExternalLink(
  host: common.UIAbilityContext | undefined,
  link: string
): Promise<LinkOpenOutcome> {
  if (!/^https?:\/\//i.test(link)) {
    return 'failed';
  }
  if (host === undefined) {
    return 'no_context';
  }
  try {
    await host.openLink(link, { appLinkingOnly: false });
    return 'opened';
  } catch (_err) {
    return 'failed';
  }
}

function isSafeAbsoluteWorkspacePath(candidate: string): boolean {
  if (!candidate.startsWith('/') || candidate.startsWith('//') || candidate.length <= 1) {
    return false;
  }
  if (/[\\\u0000-\u001f\u007f]/.test(candidate)) {
    return false;
  }
  if (/(?:^|\/)\.\.(?:\/|$)/.test(candidate)) {
    return false;
  }
  return true;
}

function resolveWorkspaceFilePath(link: string): string {
  const trimmed: string = link.trim();
  if (trimmed.length === 0) {
    return '';
  }
  const fromMarkdown: string = chatMarkdownFilePath(trimmed);
  if (fromMarkdown.length > 0) {
    return fromMarkdown;
  }
  const normalizedAbs: string = trimmed.replace(/:[1-9]\d*(?::[1-9]\d*)?$/, '');
  if (isSafeAbsoluteWorkspacePath(normalizedAbs)) {
    return normalizedAbs;
  }
  return chatWorkspaceFilePath(trimmed);
}

export function openChatWorkspaceFile(focus: WorkspaceFocusStore, sessionId: string, link: string): void {
  const path: string = resolveWorkspaceFilePath(link);
  if (path.length > 0 && sessionId.length > 0 && focus.activeSessionId === sessionId) {
    focus.openWorkspaceFile(path);
  }
}

export function linkFailureHint(outcome: LinkOpenOutcome): string {
  if (outcome === 'no_context') {
    return '当前环境无法调起浏览器，链接已复制';
  }
  return '没有可打开该链接的应用，链接已复制';
}
