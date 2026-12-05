import { JSON as ArkJson } from '@kit.ArkTS';

export type JsonRaw = string | number | boolean | object | null | undefined;
export type JsonMap = Record<string, JsonRaw>;
export type JsonList = JsonRaw[];

export function parseJsonRaw(text: string): JsonRaw {
  const trimmed: string = text.trim();
  if (trimmed.length === 0) {
    return null;
  }
  try {
    return ArkJson.parse(trimmed) as JsonRaw;
  } catch (_err) {
    return null;
  }
}

export function asJsonMap(value: JsonRaw): JsonMap | undefined {
  if (value === null || value === undefined || typeof value !== 'object' || Array.isArray(value)) {
    return undefined;
  }
  return value as JsonMap;
}

export function asJsonList(value: JsonRaw): JsonList {
  if (!Array.isArray(value)) {
    return [];
  }
  return value as JsonList;
}

export function parseJsonMap(text: string): JsonMap | undefined {
  return asJsonMap(parseJsonRaw(text));
}

export function stringifyJson(value: JsonRaw): string {
  if (value === undefined || value === null) {
    return '';
  }
  try {
    return ArkJson.stringify(value);
  } catch (_err) {
    return '';
  }
}

export function mergeJsonMaps(base: JsonMap | undefined, patch: JsonMap | undefined): JsonMap {
  const merged: JsonMap = {};
  if (base !== undefined) {
    for (const key of Object.keys(base)) {
      if (key !== '__proto__') {
        merged[key] = base[key];
      }
    }
  }
  if (patch !== undefined) {
    for (const key of Object.keys(patch)) {
      if (key !== '__proto__') {
        merged[key] = patch[key];
      }
    }
  }
  return merged;
}

export function stringifyMap(map: JsonMap): string {
  return stringifyJson(map);
}

const SNAKE_TO_CAMEL_CACHE: Map<string, string> = new Map<string, string>();
const MAX_KEY_CACHE_SIZE: number = 1024;

function toCamelKey(key: string): string {
  let out: string = '';
  for (let i: number = 0; i < key.length; i++) {
    const ch: string = key.charAt(i);
    if (ch === '_' && i + 1 < key.length) {
      const nextCode: number = key.charCodeAt(i + 1);
      if (nextCode >= 97 && nextCode <= 122) {
        out += String.fromCharCode(nextCode - 32);
        i += 1;
        continue;
      }
    }
    out += ch;
  }
  return out;
}

export function getRaw(map: JsonMap | undefined, key: string): JsonRaw {
  if (map === undefined) {
    return undefined;
  }
  const value: JsonRaw = map[key];
  if (value !== undefined) {
    return value;
  }
  let camelKey: string | undefined = SNAKE_TO_CAMEL_CACHE.get(key);
  if (camelKey === undefined) {
    camelKey = key.indexOf('_') < 0 ? key : toCamelKey(key);
    if (SNAKE_TO_CAMEL_CACHE.size < MAX_KEY_CACHE_SIZE) {
      SNAKE_TO_CAMEL_CACHE.set(key, camelKey);
    }
  }
  return camelKey === key ? undefined : map[camelKey];
}

export function hasKey(map: JsonMap | undefined, key: string): boolean {
  return getRaw(map, key) !== undefined;
}

export function unwrapList(raw: JsonRaw, keys: string[]): JsonList {
  if (Array.isArray(raw)) {
    return asJsonList(raw);
  }
  const map: JsonMap | undefined = asJsonMap(raw);
  for (let i: number = 0; i < keys.length; i++) {
    const candidate: JsonRaw = getRaw(map, keys[i]);
    if (Array.isArray(candidate)) {
      return asJsonList(candidate);
    }
  }
  return [];
}

export function getString(map: JsonMap | undefined, key: string, fallback: string = ''): string {
  const raw: JsonRaw = getRaw(map, key);
  if (typeof raw === 'string') {
    return raw;
  }
  if (typeof raw === 'number' || typeof raw === 'boolean') {
    return String(raw);
  }
  return fallback;
}

export function getTimestamp(map: JsonMap | undefined, key: string): string {
  const epochMs: number | undefined = getOptionalNumber(map, key);
  if (epochMs === undefined) {
    return getString(map, key);
  }
  const date: Date = new Date(epochMs);
  return Number.isNaN(date.getTime()) ? '' : date.toISOString();
}

export function getOptionalString(map: JsonMap | undefined, key: string): string | undefined {
  const raw: JsonRaw = getRaw(map, key);
  if (typeof raw === 'string') {
    return raw;
  }
  return undefined;
}

export function getNumber(map: JsonMap | undefined, key: string, fallback: number = 0): number {
  const raw: JsonRaw = getRaw(map, key);
  if (typeof raw === 'number' && Number.isFinite(raw)) {
    return raw;
  }
  if (typeof raw === 'string') {
    const trimmed: string = raw.trim();
    if (trimmed.length > 0) {
      const parsed: number = Number(trimmed);
      if (Number.isFinite(parsed)) {
        return parsed;
      }
    }
  }
  return fallback;
}

export function getOptionalNumber(map: JsonMap | undefined, key: string): number | undefined {
  const raw: JsonRaw = getRaw(map, key);
  if (typeof raw === 'number' && Number.isFinite(raw)) {
    return raw;
  }
  return undefined;
}

export function getBoolean(map: JsonMap | undefined, key: string, fallback: boolean = false): boolean {
  const raw: JsonRaw = getRaw(map, key);
  if (typeof raw === 'boolean') {
    return raw;
  }
  return fallback;
}

export function getOptionalBoolean(map: JsonMap | undefined, key: string): boolean | undefined {
  const raw: JsonRaw = getRaw(map, key);
  if (typeof raw === 'boolean') {
    return raw;
  }
  return undefined;
}

export function getMap(map: JsonMap | undefined, key: string): JsonMap | undefined {
  return asJsonMap(getRaw(map, key));
}

export function getList(map: JsonMap | undefined, key: string): JsonList {
  return asJsonList(getRaw(map, key));
}

export function getStringArray(map: JsonMap | undefined, key: string): string[] {
  const list: JsonList = getList(map, key);
  const result: string[] = [];
  for (let i: number = 0; i < list.length; i++) {
    const item: JsonRaw = list[i];
    if (typeof item === 'string') {
      result.push(item);
    }
  }
  return result;
}

export function getNumberArray(map: JsonMap | undefined, key: string): number[] {
  const list: JsonList = getList(map, key);
  const result: number[] = [];
  for (let i: number = 0; i < list.length; i++) {
    const item: JsonRaw = list[i];
    if (typeof item === 'number' && Number.isFinite(item)) {
      result.push(item);
    }
  }
  return result;
}

export function getBooleanRecord(map: JsonMap | undefined, key: string): Record<string, boolean> {
  const rawMap: JsonMap | undefined = getMap(map, key);
  const result: Record<string, boolean> = {};
  if (rawMap === undefined) {
    return result;
  }
  const keys: string[] = Object.keys(rawMap);
  for (let i: number = 0; i < keys.length; i++) {
    const k: string = keys[i];
    const v: JsonRaw = rawMap[k];
    if (typeof v === 'boolean') {
      result[k] = v;
    }
  }
  return result;
}

export function getStringRecord(map: JsonMap | undefined, key: string): Record<string, string> {
  const rawMap: JsonMap | undefined = getMap(map, key);
  const result: Record<string, string> = {};
  if (rawMap === undefined) {
    return result;
  }
  const keys: string[] = Object.keys(rawMap);
  for (let i: number = 0; i < keys.length; i++) {
    const k: string = keys[i];
    const v: JsonRaw = rawMap[k];
    if (typeof v === 'string') {
      result[k] = v;
    }
  }
  return result;
}

export function getRawJsonString(map: JsonMap | undefined, key: string): string | undefined {
  const raw: JsonRaw = getRaw(map, key);
  if (raw === undefined || raw === null) {
    return undefined;
  }
  if (typeof raw === 'string') {
    return raw;
  }
  const serialized: string = stringifyJson(raw);
  return serialized.length > 0 ? serialized : undefined;
}
