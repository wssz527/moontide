import {
  ContextItemDetail, ContextItemPart, ContextItemsPage, ContextItemSummary, ContextRoleGroup, ContextSummarySnapshot
} from '../models/ContextInspectorModels';
import {
  asJsonMap, getBoolean, getList, getMap, getNumber, getOptionalNumber, getOptionalString, getRaw, getString,
  JsonMap, JsonRaw, stringifyJson
} from '../transport/JsonCodec';

export function decodeContextSummary(raw: JsonRaw): ContextSummarySnapshot {
  const map: JsonMap | undefined = asJsonMap(raw);
  const tokens: JsonMap | undefined = getMap(map, 'tokens');
  const groups: ContextRoleGroup[] = [];
  for (const group of getList(map, 'groups')) {
    const entry: JsonMap | undefined = asJsonMap(group);
    if (entry !== undefined) {
      groups.push({ role: getString(entry, 'role'), count: getNumber(entry, 'count'), tokens: getNumber(entry, 'tokens') });
    }
  }
  return {
    sessionId: getString(map, 'session_id'), agentId: getString(map, 'agent_id'),
    tokens: { used: getNumber(tokens, 'used'), max: getNumber(tokens, 'max') }, groups: groups
  };
}

function decodeContextItem(map: JsonMap | undefined): ContextItemSummary {
  return {
    id: getString(map, 'id'), role: getString(map, 'role'), segment: getOptionalString(map, 'segment'),
    sequence: getOptionalNumber(map, 'sequence'), name: getOptionalString(map, 'name'),
    preview: getString(map, 'preview'), tokens: getNumber(map, 'tokens'), hasMedia: getBoolean(map, 'has_media')
  };
}

function decodeContextItemList(map: JsonMap | undefined, key: string): ContextItemSummary[] {
  const items: ContextItemSummary[] = [];
  for (const raw of getList(map, key)) {
    const entry: JsonMap | undefined = asJsonMap(raw);
    if (entry !== undefined) {
      items.push(decodeContextItem(entry));
    }
  }
  return items;
}

export function decodeContextItemsPage(raw: JsonRaw): ContextItemsPage {
  const map: JsonMap | undefined = asJsonMap(raw);
  return {
    summary: decodeContextSummary(getRaw(map, 'summary')),
    tools: decodeContextItemList(map, 'tools'), items: decodeContextItemList(map, 'items'),
    offset: getNumber(map, 'offset'), limit: getNumber(map, 'limit'), total: getNumber(map, 'total'),
    hasMore: getBoolean(map, 'has_more')
  };
}

export function decodeContextItemDetail(raw: JsonRaw): ContextItemDetail {
  const map: JsonMap | undefined = asJsonMap(raw);
  const parts: ContextItemPart[] = [];
  for (const rawPart of getList(map, 'parts')) {
    const part: JsonMap | undefined = asJsonMap(rawPart);
    if (part !== undefined) {
      const data: JsonRaw = getRaw(part, 'data');
      parts.push({ kind: getString(part, 'kind'), name: getOptionalString(part, 'name'),
        text: getOptionalString(part, 'text'), dataRawJson: data === undefined ? undefined : data === null ? 'null' : stringifyJson(data) });
    }
  }
  const source: JsonRaw = getRaw(map, 'raw');
  return { item: decodeContextItem(getMap(map, 'item') ?? map), parts: parts,
    rawJson: typeof source === 'string' ? source : source === null ? 'null' : stringifyJson(source) };
}
