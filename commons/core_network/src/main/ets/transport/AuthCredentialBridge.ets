import { RelayRegion } from '../models/ProtocolEnvelope';
import { getString, JsonMap, parseJsonMap } from './JsonCodec';

export interface IAuthCredentialProvider {
  getRelayCookie(region: RelayRegion): string;
  getRelayAccountId?(region: RelayRegion): string;
  getRememberedRelayDeviceId?(region: RelayRegion): string;
  rememberRelayDevice?(region: RelayRegion, accountId: string, deviceId: string, alias?: string): Promise<void>;
  setRelayCookie(region: RelayRegion, cookieValue: string, expectedAccountId?: string): Promise<void>;
  clearRelayCookie(region: RelayRegion, expectedAccountId?: string): Promise<void>;
  getLocalBaseUrl(): string;
  getLocalBearerToken(): string;
  setLocalConnection(baseUrl: string, bearerToken: string): Promise<void>;
  clearLocalConnection(): Promise<void>;
}

export class InMemoryAuthCredentialProvider implements IAuthCredentialProvider {
  private readonly cookies: Map<RelayRegion, string> = new Map<RelayRegion, string>();
  private localBaseUrl: string = '';
  private localBearerToken: string = '';

  getRelayCookie(region: RelayRegion): string {
    return this.cookies.get(region) ?? '';
  }

  async setRelayCookie(region: RelayRegion, cookieValue: string): Promise<void> {
    const trimmed: string = cookieValue.trim();
    if (trimmed.length === 0) {
      this.cookies.delete(region);
      return;
    }
    this.cookies.set(region, trimmed);
  }

  async clearRelayCookie(region: RelayRegion): Promise<void> {
    this.cookies.delete(region);
  }

  getLocalBaseUrl(): string {
    return this.localBaseUrl;
  }

  getLocalBearerToken(): string {
    return this.localBearerToken;
  }

  async setLocalConnection(baseUrl: string, bearerToken: string): Promise<void> {
    this.localBaseUrl = baseUrl.trim().replace(/\/+$/, '');
    this.localBearerToken = bearerToken.trim();
  }

  async clearLocalConnection(): Promise<void> {
    this.localBaseUrl = '';
    this.localBearerToken = '';
  }
}

export type PairingTargetKind = 'relay_device' | 'local_server';

export interface ParsedPairingTarget {
  kind: PairingTargetKind;
  region: RelayRegion;
  deviceId: string;
  localBaseUrl: string;
  bearerToken: string;
  sessionCookie: string;
  alias: string;
}

function parseQueryString(query: string): Map<string, string> {
  const result: Map<string, string> = new Map<string, string>();
  const trimmed: string = query.startsWith('?') ? query.substring(1) : query;
  if (trimmed.length === 0) {
    return result;
  }
  const pairs: string[] = trimmed.split('&');
  for (let i: number = 0; i < pairs.length; i++) {
    const part: string = pairs[i];
    if (part.length === 0) {
      continue;
    }
    const eq: number = part.indexOf('=');
    if (eq < 0) {
      result.set(decodeURIComponentSafe(part), '');
    } else {
      const k: string = decodeURIComponentSafe(part.substring(0, eq));
      const v: string = decodeURIComponentSafe(part.substring(eq + 1));
      result.set(k, v);
    }
  }
  return result;
}

function decodeURIComponentSafe(input: string): string {
  try {
    return decodeURIComponent(input.replace(/\+/g, ' '));
  } catch (_err) {
    return input;
  }
}

export function extractCookieValue(cookieHeader: string, cookieName: string): string {
  if (cookieHeader.length === 0) {
    return '';
  }
  const parts: string[] = cookieHeader.split(';');
  const prefix: string = `${cookieName}=`;
  for (let i: number = 0; i < parts.length; i++) {
    const piece: string = parts[i].trim();
    if (piece.startsWith(prefix)) {
      return piece.substring(prefix.length).trim();
    }
  }
  return '';
}

export function parsePairingPayload(rawInput: string, fallbackRegion: RelayRegion = 'mainland-cn'): ParsedPairingTarget | undefined {
  const text: string = rawInput.trim();
  if (text.length === 0) {
    return undefined;
  }

  if (text.startsWith('{') && text.endsWith('}')) {
    const obj: JsonMap | undefined = parseJsonMap(text);
    if (obj !== undefined) {
      const embeddedUrl: string = getString(obj, 'url') || getString(obj, 'base_url') || getString(obj, 'local_base_url');
      const deviceId: string = getString(obj, 'device_id') || getString(obj, 'deviceId');
      const token: string = getString(obj, 'token') || getString(obj, 'bearer_token');
      const cookie: string = getString(obj, 'cookie') || getString(obj, 'code-rc-session');
      const alias: string = getString(obj, 'alias') || getString(obj, 'name');
      const regionStr: string = getString(obj, 'region');
      const region: RelayRegion = regionStr === 'global' ? 'global' : fallbackRegion;
      if (embeddedUrl.length > 0) {
        const parsed: ParsedPairingTarget | undefined = parsePairingPayload(embeddedUrl, region);
        if (parsed !== undefined) {
          return {
            kind: parsed.kind,
            region: parsed.region,
            deviceId: deviceId.length > 0 ? deviceId : parsed.deviceId,
            localBaseUrl: parsed.localBaseUrl,
            bearerToken: token.length > 0 ? token : parsed.bearerToken,
            sessionCookie: cookie.length > 0 ? cookie : parsed.sessionCookie,
            alias: alias.length > 0 ? alias : parsed.alias
          };
        }
      }
      if (deviceId.length > 0) {
        return {
          kind: 'relay_device',
          region: region,
          deviceId: deviceId,
          localBaseUrl: '',
          bearerToken: token,
          sessionCookie: cookie,
          alias: alias
        };
      }
    }
  }

  if (text.startsWith('http://') || text.startsWith('https://')) {
    const hashIdx: number = text.indexOf('#');
    const withoutHash: string = hashIdx >= 0 ? text.substring(0, hashIdx) : text;
    const hashPart: string = hashIdx >= 0 ? text.substring(hashIdx + 1).replace(/^[/?]+/, '') : '';
    const queryIdx: number = withoutHash.indexOf('?');
    const basePart: string = queryIdx >= 0 ? withoutHash.substring(0, queryIdx) : withoutHash;
    const queryPart: string = queryIdx >= 0 ? withoutHash.substring(queryIdx + 1) : '';
    const params: Map<string, string> = parseQueryString(queryPart);
    if (hashPart.length > 0) {
      const hashParams: Map<string, string> = parseQueryString(hashPart);
      hashParams.forEach((val: string, key: string) => {
        if (!params.has(key) || (params.get(key) ?? '').length === 0) {
          params.set(key, val);
        }
      });
    }

    const schemeEnd: number = basePart.indexOf('://') + 3;
    const pathStart: number = basePart.indexOf('/', schemeEnd);
    const origin: string = pathStart >= 0 ? basePart.substring(0, pathStart) : basePart;
    const hostPort: string = origin.substring(schemeEnd).toLowerCase();
    const path: string = pathStart >= 0 ? basePart.substring(pathStart) : '/';

    const token: string = params.get('token') ?? params.get('access_token') ?? '';
    const cookie: string = params.get('cookie') ?? params.get('code-rc-session') ?? '';
    const alias: string = params.get('alias') ?? params.get('name') ?? '';

    const isMainlandRelay: boolean = hostPort === 'code-rc.kimi.com';
    const isGlobalRelay: boolean = hostPort === 'code-rc.kimi.ai';
    if (isMainlandRelay || isGlobalRelay) {
      const region: RelayRegion = isGlobalRelay ? 'global' : 'mainland-cn';
      let deviceId: string = params.get('device_id') ?? params.get('deviceId') ?? '';
      const deviceMatch: RegExpMatchArray | null = path.match(/^\/devices\/([^/]+)/);
      if (deviceMatch !== null && deviceMatch.length > 1) {
        deviceId = decodeURIComponentSafe(deviceMatch[1]);
      }
      return {
        kind: 'relay_device',
        region: region,
        deviceId: deviceId,
        localBaseUrl: '',
        bearerToken: token,
        sessionCookie: cookie,
        alias: alias
      };
    }

    let localDeviceId: string = params.get('device_id') ?? params.get('deviceId') ?? '';
    const localDeviceMatch: RegExpMatchArray | null = path.match(/^\/devices\/([^/]+)/);
    if (localDeviceMatch !== null && localDeviceMatch.length > 1) {
      localDeviceId = decodeURIComponentSafe(localDeviceMatch[1]);
    }
    return {
      kind: 'local_server',
      region: fallbackRegion,
      deviceId: localDeviceId,
      localBaseUrl: origin.replace(/\/+$/, ''),
      bearerToken: token,
      sessionCookie: cookie,
      alias: alias
    };
  }

  if (text.startsWith('kimicode://')) {
    const queryIdx: number = text.indexOf('?');
    const params: Map<string, string> = queryIdx >= 0
      ? parseQueryString(text.substring(queryIdx + 1))
      : new Map<string, string>();
    const targetUrl: string = params.get('url') ?? params.get('origin') ?? '';
    if (targetUrl.length > 0) {
      return parsePairingPayload(targetUrl, fallbackRegion);
    }
    const deviceId: string = params.get('device_id') ?? params.get('deviceId') ?? '';
    const regionParam: string = params.get('region') ?? '';
    const region: RelayRegion = regionParam === 'global' ? 'global' : fallbackRegion;
    if (deviceId.length > 0) {
      return {
        kind: 'relay_device',
        region: region,
        deviceId: deviceId,
        localBaseUrl: '',
        bearerToken: params.get('token') ?? '',
        sessionCookie: params.get('cookie') ?? '',
        alias: params.get('alias') ?? ''
      };
    }
  }

  if (/^[a-zA-Z0-9_-]{8,80}$/.test(text)) {
    return {
      kind: 'relay_device',
      region: fallbackRegion,
      deviceId: text,
      localBaseUrl: '',
      bearerToken: '',
      sessionCookie: '',
      alias: ''
    };
  }

  return undefined;
}
