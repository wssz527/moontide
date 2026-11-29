import { RelayRegion } from '../models/ProtocolEnvelope';
import { DataSourceMode } from '../datasource/IRemoteDataSource';

export const RELAY_COOKIE_NAME: string = 'code-rc-session';

export interface QueryPair {
  key: string;
  value: string;
}

export class RouteBuilder {
  static relayOrigin(region: RelayRegion): string {
    return region === 'global' ? 'https://code-rc.kimi.ai' : 'https://code-rc.kimi.com';
  }

  static relayLoginUrl(region: RelayRegion): string {
    return `${RouteBuilder.relayOrigin(region)}/`;
  }

  static normalizeOrigin(origin: string): string {
    return origin.trim().replace(/\/+$/, '');
  }

  static encodePathSegment(segment: string): string {
    return encodeURIComponent(segment);
  }

  static encodeRelativePath(relativePath: string): string {
    const cleaned: string = relativePath.replace(/^\/+/, '');
    if (cleaned.length === 0) {
      return '';
    }
    const segments: string[] = cleaned.split('/');
    const encoded: string[] = [];
    for (let i: number = 0; i < segments.length; i++) {
      encoded.push(encodeURIComponent(segments[i]));
    }
    return encoded.join('/');
  }

  static appendQuery(baseUrl: string, query?: QueryPair[]): string {
    if (query === undefined || query.length === 0) {
      return baseUrl;
    }
    const parts: string[] = [];
    for (let i: number = 0; i < query.length; i++) {
      const pair: QueryPair = query[i];
      parts.push(`${encodeURIComponent(pair.key)}=${encodeURIComponent(pair.value)}`);
    }
    if (parts.length === 0) {
      return baseUrl;
    }
    const sep: string = baseUrl.indexOf('?') >= 0 ? '&' : '?';
    return `${baseUrl}${sep}${parts.join('&')}`;
  }

  static buildRelayUrl(
    mode: DataSourceMode,
    region: RelayRegion,
    path: string,
    localBaseUrl: string = '',
    query?: QueryPair[]
  ): string {
    const normalizedPath: string = path.startsWith('/') ? path : `/${path}`;
    const origin: string = mode === 'live_local' && localBaseUrl.trim().length > 0
      ? RouteBuilder.normalizeOrigin(localBaseUrl)
      : RouteBuilder.relayOrigin(region);
    return RouteBuilder.appendQuery(`${origin}${normalizedPath}`, query);
  }

  static buildDeviceRestUrl(
    mode: DataSourceMode,
    region: RelayRegion,
    deviceId: string,
    apiPath: string,
    hostId: string = '',
    localBaseUrl: string = '',
    query?: QueryPair[]
  ): string {
    const normalizedApiPath: string = apiPath.startsWith('/') ? apiPath : `/${apiPath}`;
    let basePrefix: string = '';
    if (mode === 'live_local') {
      basePrefix = RouteBuilder.normalizeOrigin(localBaseUrl);
    } else {
      const origin: string = RouteBuilder.relayOrigin(region);
      basePrefix = `${origin}/devices/${RouteBuilder.encodePathSegment(deviceId)}`;
    }
    const trimmedHost: string = hostId.trim();
    const finalPath: string = trimmedHost.length > 0
      ? `${basePrefix}/api/v1/hosts/${RouteBuilder.encodePathSegment(trimmedHost)}/proxy${normalizedApiPath}`
      : `${basePrefix}${normalizedApiPath}`;
    return RouteBuilder.appendQuery(finalPath, query);
  }

  static isSshProxyUrl(url: string): boolean {
    const path: string = url.split(/[?#]/, 1)[0];
    const apiStart: number = path.search(/\/api\/v\d+\//);
    return apiStart >= 0 && /^\/api\/v1\/hosts\/[^/]+\/proxy(?:\/|$)/.test(path.substring(apiStart));
  }

  static buildDeviceWsUrl(
    mode: DataSourceMode,
    region: RelayRegion,
    deviceId: string,
    localBaseUrl: string = '',
    hostId: string = ''
  ): string {
    const url: string = RouteBuilder.buildDeviceRestUrl(mode, region, deviceId, '/api/v1/ws', hostId, localBaseUrl);
    if (url.startsWith('https://')) {
      return `wss://${url.substring(8)}`;
    }
    if (url.startsWith('http://')) {
      return `ws://${url.substring(7)}`;
    }
    return `ws://${url}`;
  }
}
