export interface ContextRoleGroup {
  role: string;
  count: number;
  tokens: number;
}

export interface ContextTokenUsage {
  used: number;
  max: number;
}

export interface ContextSummarySnapshot {
  sessionId: string;
  agentId: string;
  tokens: ContextTokenUsage;
  groups: ContextRoleGroup[];
}

export interface ContextItemSummary {
  id: string;
  role: string;
  segment?: string;
  sequence?: number;
  name?: string;
  preview: string;
  tokens: number;
  hasMedia: boolean;
}

export interface ContextItemsPage {
  summary: ContextSummarySnapshot;
  tools: ContextItemSummary[];
  items: ContextItemSummary[];
  offset: number;
  limit: number;
  total: number;
  hasMore: boolean;
}

export interface ContextItemPart {
  kind: string;
  name?: string;
  text?: string;
  dataRawJson?: string;
}

export interface ContextItemDetail {
  item: ContextItemSummary;
  parts: ContextItemPart[];
  rawJson: string;
}

export interface ListContextItemsRequest {
  agentId?: string;
  role?: string;
  offset?: number;
  limit?: number;
}
