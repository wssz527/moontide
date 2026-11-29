import { TurnItemState } from './ConversationModels';
import { InteractionState } from './InteractionAndTaskModels';
import { getMap, getOptionalString, JsonMap, parseJsonMap } from '../transport/JsonCodec';

export type SmartUiRendererKind = 'plan_review' | 'mermaid' | 'svg' | 'html' |
  'unknown_display' | 'unknown_turn_item' | 'unknown_interaction';

export type SmartUiActionType = 'open_preview' | 'copy_source' | 'submit_plan_review' |
  'open_external_link' | 'quote_to_composer' | 'dismiss';

export interface SmartUiPayload {
  kind: SmartUiRendererKind;
  title: string;
  source: string;
  rawJson: string;
  sessionId: string;
  interactionId: string;
}

export interface SmartUiAction {
  type: SmartUiActionType;
  payload: SmartUiPayload;
  value?: string;
}

export function classifyCodeFenceForSmartUi(language: string, code: string): SmartUiRendererKind | '' {
  const lang: string = language.trim().toLowerCase().split(/\s+/, 1)[0];
  if (lang === 'mermaid' || lang === 'svg' || lang === 'html') {
    return code.trim().length > 0 ? lang : '';
  }
  if (lang === 'xml' && /^(?:<\?xml[^>]*>\s*)?<svg(?:\s|\/?>)/i.test(code.trim())) {
    return 'svg';
  }
  return '';
}

export function readSmartUiDisplayKind(displayRawJson: string): string {
  const display: JsonMap | undefined = parseJsonMap(displayRawJson);
  const kind: string = getOptionalString(display, 'kind') ?? '';
  switch (kind) {
    case 'command':
      return 'shell';
    case 'file_io': {
      const operation: string | undefined = getOptionalString(display, 'operation');
      if (operation === 'write' && getOptionalString(display, 'content') !== undefined) {
        return 'file';
      }
      if (operation === 'edit' && getOptionalString(display, 'before') !== undefined &&
        getOptionalString(display, 'after') !== undefined) {
        return 'diff';
      }
      return 'fileop';
    }
    case 'file_content':
      return 'file';
    case 'file_op':
      return 'fileop';
    case 'url_fetch':
      return 'url';
    case 'agent_call':
    case 'skill_call':
      return 'invocation';
    case 'todo_list':
      return 'todo';
    default:
      return kind;
  }
}

export function isKnownToolDisplayKind(kind: string): boolean {
  switch (kind) {
    case 'plan_review':
    case 'shell':
    case 'diff':
    case 'file':
    case 'fileop':
    case 'url':
    case 'search':
    case 'invocation':
    case 'todo':
    case 'browser':
    case 'generic':
      return true;
    default:
      return false;
  }
}

export function extractSmartUiFromToolDisplay(displayKind: string, displayRawJson: string, sessionId: string,
  interactionId: string): SmartUiPayload | null {
  if (displayKind === 'plan_review') {
    const display: JsonMap | undefined = parseJsonMap(displayRawJson);
    const source: string = getOptionalString(display, 'plan') ?? getOptionalString(getMap(display, 'review'), 'plan') ?? '';
    return { kind: 'plan_review', title: '实施计划', source: source, rawJson: displayRawJson,
      sessionId: sessionId, interactionId: interactionId };
  }
  if (displayKind.length === 0 || isKnownToolDisplayKind(displayKind)) {
    return null;
  }
  return { kind: 'unknown_display', title: displayKind, source: '', rawJson: displayRawJson,
    sessionId: sessionId, interactionId: interactionId };
}

export function extractSmartUiFromTurnItem(item: TurnItemState, sessionId: string): SmartUiPayload | null {
  if (item.rawType.length > 0) {
    return { kind: 'unknown_turn_item', title: item.rawType, source: item.text, rawJson: item.rawItemJson,
      sessionId: sessionId, interactionId: item.interactionId };
  }
  const kind: string = item.displayKind || item.planReview?.kind || readSmartUiDisplayKind(item.displayRawJson);
  const payload: SmartUiPayload | null = extractSmartUiFromToolDisplay(kind, item.displayRawJson, sessionId, item.interactionId);
  if (payload !== null && item.planReview !== undefined) {
    payload.source = item.planReview.plan;
  }
  return payload;
}

export function extractSmartUiFromInteraction(interaction: InteractionState): SmartUiPayload | null {
  if (interaction.isSupported) {
    return null;
  }
  return { kind: 'unknown_interaction', title: interaction.rawKind, source: '', rawJson: interaction.rawPayloadJson,
    sessionId: interaction.sessionId, interactionId: interaction.interactionId };
}
