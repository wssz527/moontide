import { rcp } from '@kit.RemoteCommunicationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { RelayOAuthExchangeRequest } from '../models/AuthAndDeviceModels';
import { RelayRegion, RemoteApiError, RemoteErrorCode } from '../models/ProtocolEnvelope';
import { extractCookieValue } from './AuthCredentialBridge';
import { getRaw, getString, JsonMap, JsonRaw, parseJsonMap, stringifyJson } from './JsonCodec';
import { RELAY_COOKIE_NAME, RouteBuilder } from './RouteBuilder';

const LOG_DOMAIN: number = 0x0000;
const LOG_TAG: string = 'KimiOAuthDevice';

export const KIMI_CODE_OAUTH_CLIENT_ID: string = '17e5f671-d194-4dfb-9706-5516cb48c098';
export const KIMI_OAUTH_DEVICE_GRANT_TYPE: string = 'urn:ietf:params:oauth:grant-type:device_code';

export interface RelayOAuthDeviceSession {
  region: RelayRegion;
  userCode: string;
  deviceCode: string;
  verificationUri: string;
  verificationUriComplete: string;
  hasCompleteVerificationUri: boolean;
  expiresIn: number;
  intervalSec: number;
}

export type RelayOAuthPollStatus = 'authenticated' | 'pending' | 'expired' | 'denied' | 'error';

export interface RelayOAuthPollResult {
  status: RelayOAuthPollStatus;
  slowDown: boolean;
  accessToken: string;
  refreshToken: string;
  expiresIn: number;
  errorCode: string;
  message: string;
}

export type PastedRelayCredentialKind = 'session_cookie' | 'oauth_token';

export interface ParsedPastedRelayCredential {
  kind: PastedRelayCredentialKind;
  sessionCookie: string;
  accessToken: string;
  refreshToken: string;
  expiresIn: number;
}

let processDeviceId: string = '';

export function resolveKimiOAuthHost(region: RelayRegion): string {
  return region === 'global' ? 'https://auth.kimi.ai' : 'https://auth.kimi.com';
}

export function getOrCreateOAuthDeviceId(): string {
  if (processDeviceId.length === 32) {
    return processDeviceId;
  }
  const hexChars: string = '0123456789abcdef';
  let result: string = '';
  for (let i: number = 0; i < 32; i++) {
    const idx: number = Math.floor(Math.random() * 16);
    result += hexChars.charAt(idx);
  }
  processDeviceId = result;
  return processDeviceId;
}

export function encodeDeviceAuthorizationBody(clientId: string = KIMI_CODE_OAUTH_CLIENT_ID): string {
  return `client_id=${encodeURIComponent(clientId)}`;
}

export function encodeDeviceTokenPollBody(
  deviceCode: string,
  clientId: string = KIMI_CODE_OAUTH_CLIENT_ID
): string {
  return `client_id=${encodeURIComponent(clientId)}&device_code=${encodeURIComponent(deviceCode)}&grant_type=${encodeURIComponent(KIMI_OAUTH_DEVICE_GRANT_TYPE)}`;
}

function parsePositiveIntField(map: JsonMap | undefined, key: string, fallback: number): number {
  const raw: JsonRaw = getRaw(map, key);
  if (typeof raw === 'number' && Number.isFinite(raw) && raw > 0) {
    return Math.floor(raw);
  }
  if (typeof raw === 'string' && raw.trim().length > 0) {
    const parsed: number = Number(raw.trim());
    if (Number.isFinite(parsed) && parsed > 0) {
      return Math.floor(parsed);
    }
  }
  return fallback;
}

function parseExpiresAtMs(raw: JsonRaw): number | undefined {
  if (typeof raw === 'number' && Number.isFinite(raw) && raw > 0) {
    return raw > 1000000000000 ? raw : raw * 1000;
  }
  if (typeof raw === 'string') {
    const trimmed: string = raw.trim();
    if (trimmed.length === 0) {
      return undefined;
    }
    const numeric: number = Number(trimmed);
    if (Number.isFinite(numeric) && numeric > 0) {
      return numeric > 1000000000000 ? numeric : numeric * 1000;
    }
    const parsedDate: number = Date.parse(trimmed);
    if (!Number.isNaN(parsedDate) && parsedDate > 0) {
      return parsedDate;
    }
  }
  return undefined;
}

function extractOAuthErrorMessage(map: JsonMap | undefined, statusCode: number): string {
  const description: string = getString(map, 'error_description').trim()
    || getString(map, 'message').trim()
    || getString(map, 'detail').trim()
    || getString(map, 'msg').trim()
    || getString(map, 'error').trim();
  if (description.length > 0) {
    return description;
  }
  if (statusCode >= 500) {
    return `授权服务暂不可用（HTTP ${statusCode}）`;
  }
  return `授权请求失败（HTTP ${statusCode}）`;
}

export function decodeDeviceAuthorizationResponse(
  region: RelayRegion,
  statusCode: number,
  bodyText: string
): RelayOAuthDeviceSession {
  const map: JsonMap | undefined = parseJsonMap(bodyText);
  if (statusCode !== 200 || map === undefined) {
    throw new RemoteApiError({
      message: extractOAuthErrorMessage(map, statusCode),
      httpStatus: statusCode,
      bizCode: statusCode === 429 ? RemoteErrorCode.HTTP_RATE_LIMITED : RemoteErrorCode.INVALID_RESPONSE,
      recoverable: true
    });
  }
  const userCode: string = getString(map, 'user_code').trim();
  const deviceCode: string = getString(map, 'device_code').trim();
  const verificationUri: string = getString(map, 'verification_uri').trim();
  const rawComplete: string = getString(map, 'verification_uri_complete').trim();
  const verificationUriComplete: string = rawComplete.length > 0 ? rawComplete : verificationUri;
  if (userCode.length === 0 || deviceCode.length === 0 || verificationUriComplete.length === 0) {
    throw new RemoteApiError({
      message: '授权服务返回的数据不完整，请重试。',
      httpStatus: statusCode,
      bizCode: RemoteErrorCode.INVALID_RESPONSE,
      recoverable: true
    });
  }
  return {
    region: region,
    userCode: userCode,
    deviceCode: deviceCode,
    verificationUri: verificationUri,
    verificationUriComplete: verificationUriComplete,
    hasCompleteVerificationUri: rawComplete.length > 0,
    expiresIn: parsePositiveIntField(map, 'expires_in', 1800),
    intervalSec: parsePositiveIntField(map, 'interval', 5)
  };
}

export function decodeDeviceTokenPollResponse(statusCode: number, bodyText: string): RelayOAuthPollResult {
  const map: JsonMap | undefined = parseJsonMap(bodyText);
  if (statusCode === 200 && map !== undefined) {
    const accessToken: string = getString(map, 'access_token').trim();
    if (accessToken.length > 0) {
      return {
        status: 'authenticated',
        slowDown: false,
        accessToken: accessToken,
        refreshToken: getString(map, 'refresh_token').trim(),
        expiresIn: parsePositiveIntField(map, 'expires_in', 3600),
        errorCode: '',
        message: ''
      };
    }
  }
  const errorCode: string = getString(map, 'error').trim();
  const rawDescription: string = getString(map, 'error_description').trim()
    || getString(map, 'message').trim()
    || getString(map, 'detail').trim();
  if (errorCode === 'authorization_pending') {
    return {
      status: 'pending',
      slowDown: false,
      accessToken: '',
      refreshToken: '',
      expiresIn: 0,
      errorCode: errorCode,
      message: rawDescription.length > 0 ? rawDescription : '等待在浏览器中确认授权…'
    };
  }
  if (errorCode === 'slow_down') {
    return {
      status: 'pending',
      slowDown: true,
      accessToken: '',
      refreshToken: '',
      expiresIn: 0,
      errorCode: errorCode,
      message: rawDescription.length > 0 ? rawDescription : '轮询过于频繁，已放慢检查间隔。'
    };
  }
  if (errorCode === 'expired_token') {
    return {
      status: 'expired',
      slowDown: false,
      accessToken: '',
      refreshToken: '',
      expiresIn: 0,
      errorCode: errorCode,
      message: rawDescription.length > 0 ? rawDescription : '授权码已过期，请重新获取。'
    };
  }
  if (errorCode === 'access_denied') {
    return {
      status: 'denied',
      slowDown: false,
      accessToken: '',
      refreshToken: '',
      expiresIn: 0,
      errorCode: errorCode,
      message: rawDescription.length > 0 ? rawDescription : '授权已取消或被拒绝。'
    };
  }
  return {
    status: 'error',
    slowDown: false,
    accessToken: '',
    refreshToken: '',
    expiresIn: 0,
    errorCode: errorCode.length > 0 ? errorCode : `http_${statusCode}`,
    message: extractOAuthErrorMessage(map, statusCode)
  };
}

function extractCookieFromSetCookieEntry(entry: string): string {
  const direct: string = extractCookieValue(entry, RELAY_COOKIE_NAME);
  if (direct.length > 0) {
    return direct;
  }
  if (entry.indexOf(',') >= 0) {
    const segments: string[] = entry.split(',');
    for (let i: number = 0; i < segments.length; i++) {
      const candidate: string = extractCookieValue(segments[i], RELAY_COOKIE_NAME);
      if (candidate.length > 0) {
        return candidate;
      }
    }
  }
  return '';
}

export function extractRelaySessionCookieFromHeaders(
  headers: rcp.ResponseHeaders | undefined,
  cookies?: rcp.ResponseCookie[]
): string {
  if (headers !== undefined) {
    const rawSetCookie: string | string[] | undefined = headers['set-cookie'] ?? headers['Set-Cookie'];
    if (typeof rawSetCookie === 'string') {
      const extracted: string = extractCookieFromSetCookieEntry(rawSetCookie);
      if (extracted.length > 0) {
        return extracted;
      }
    } else if (Array.isArray(rawSetCookie)) {
      for (let i: number = 0; i < rawSetCookie.length; i++) {
        const extracted: string = extractCookieFromSetCookieEntry(rawSetCookie[i]);
        if (extracted.length > 0) {
          return extracted;
        }
      }
    }
  }
  if (cookies !== undefined) {
    for (let i: number = 0; i < cookies.length; i++) {
      const item: rcp.ResponseCookie = cookies[i];
      const val: string = (item.value ?? '').trim();
      if (item.name === RELAY_COOKIE_NAME && val.length > 0) {
        return val;
      }
    }
  }
  return '';
}

export function parsePastedRelayCredential(
  raw: string,
  nowMs: number = Date.now()
): ParsedPastedRelayCredential | undefined {
  const text: string = raw.trim();
  if (text.length === 0) {
    return undefined;
  }

  if (text.startsWith('{') && text.endsWith('}')) {
    const map: JsonMap | undefined = parseJsonMap(text);
    if (map === undefined) {
      return undefined;
    }
    const accessToken: string = getString(map, 'access_token').trim();
    const refreshToken: string = getString(map, 'refresh_token').trim();
    if (accessToken.length > 0 && refreshToken.length > 0) {
      let expiresIn: number = parsePositiveIntField(map, 'expires_in', 0);
      const expiresAtMs: number | undefined = parseExpiresAtMs(getRaw(map, 'expires_at'));
      if (expiresAtMs !== undefined) {
        const remainingSec: number = Math.floor((expiresAtMs - nowMs) / 1000);
        if (remainingSec > 0) {
          expiresIn = remainingSec;
        } else if (expiresIn <= 0) {
          expiresIn = 60;
        }
      }
      if (expiresIn <= 0) {
        expiresIn = 3600;
      }
      return {
        kind: 'oauth_token',
        sessionCookie: '',
        accessToken: accessToken,
        refreshToken: refreshToken,
        expiresIn: expiresIn
      };
    }
    const embeddedCookie: string = getString(map, RELAY_COOKIE_NAME).trim()
      || getString(map, 'session_cookie').trim()
      || getString(map, 'cookie').trim();
    if (embeddedCookie.length > 0) {
      const normalized: string = extractCookieValue(embeddedCookie, RELAY_COOKIE_NAME) || embeddedCookie;
      return {
        kind: 'session_cookie',
        sessionCookie: normalized,
        accessToken: '',
        refreshToken: '',
        expiresIn: 0
      };
    }
    return undefined;
  }

  const strippedHeader: string = text.replace(/^cookie\s*:\s*/i, '').trim();
  const namedCookie: string = extractCookieValue(strippedHeader, RELAY_COOKIE_NAME);
  if (namedCookie.length > 0) {
    return {
      kind: 'session_cookie',
      sessionCookie: namedCookie,
      accessToken: '',
      refreshToken: '',
      expiresIn: 0
    };
  }

  if (
    strippedHeader.startsWith('http://') ||
    strippedHeader.startsWith('https://') ||
    strippedHeader.startsWith('{') ||
    strippedHeader.startsWith('[') ||
    strippedHeader.indexOf(';') >= 0 ||
    /\s/.test(strippedHeader)
  ) {
    return undefined;
  }

  if (/^[A-Za-z0-9._~+/%:-]{12,}={0,2}$/.test(strippedHeader)) {
    return {
      kind: 'session_cookie',
      sessionCookie: strippedHeader,
      accessToken: '',
      refreshToken: '',
      expiresIn: 0
    };
  }

  return undefined;
}

export class RelayOAuthDeviceClient {
  private session: rcp.Session | undefined = undefined;
  private readonly deviceId: string;

  constructor(deviceId?: string) {
    const trimmed: string = (deviceId ?? '').trim();
    this.deviceId = trimmed.length > 0 ? trimmed : getOrCreateOAuthDeviceId();
  }

  getDeviceId(): string {
    return this.deviceId;
  }

  dispose(): void {
    if (this.session !== undefined) {
      try {
        this.session.close();
      } catch (_err) {
      }
      this.session = undefined;
    }
  }

  close(): void {
    this.dispose();
  }

  private createSessionConfig(timeoutMs: number): rcp.SessionConfiguration {
    return {
      requestConfiguration: {
        transfer: {
          timeout: {
            connectMs: Math.min(timeoutMs, 12000),
            transferMs: timeoutMs
          }
        }
      }
    };
  }

  private openSession(timeoutMs: number): rcp.Session {
    try {
      return rcp.createSession(this.createSessionConfig(timeoutMs));
    } catch (err) {
      throw this.mapTransportError(err as BusinessError);
    }
  }

  private getOAuthSession(): rcp.Session {
    if (this.session === undefined) {
      this.session = this.openSession(15000);
    }
    return this.session;
  }

  private buildOAuthHeaders(): rcp.RequestHeaders {
    const headers: rcp.RequestHeaders = {};
    headers['X-Msh-Platform'] = 'kimi_code_cli';
    headers['X-Msh-Version'] = '0.0.0';
    headers['X-Msh-Device-Id'] = this.deviceId;
    headers['Accept'] = 'application/json';
    headers['Content-Type'] = 'application/x-www-form-urlencoded';
    return headers;
  }

  private mapTransportError(err: BusinessError): RemoteApiError {
    const code: number = err.code ?? -1;
    hilog.warn(LOG_DOMAIN, LOG_TAG, 'OAuth RCP transport error code=%{public}d', code);
    const msg: string = err.message !== undefined && err.message.length > 0
      ? err.message
      : '网络请求失败，请检查网络连接后重试。';
    return new RemoteApiError({
      message: msg,
      httpStatus: 0,
      bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE,
      recoverable: true
    });
  }

  async startDeviceAuthorization(region: RelayRegion): Promise<RelayOAuthDeviceSession> {
    const url: string = `${resolveKimiOAuthHost(region)}/api/oauth/device_authorization`;
    const req: rcp.Request = new rcp.Request(
      url,
      'POST',
      this.buildOAuthHeaders(),
      encodeDeviceAuthorizationBody(KIMI_CODE_OAUTH_CLIENT_ID)
    );
    let response: rcp.Response;
    try {
      response = await this.getOAuthSession().fetch(req);
    } catch (err) {
      throw err instanceof RemoteApiError ? err : this.mapTransportError(err as BusinessError);
    }
    const text: string = response.toString() ?? '';
    return decodeDeviceAuthorizationResponse(region, response.statusCode, text);
  }

  async pollDeviceToken(region: RelayRegion, deviceCode: string): Promise<RelayOAuthPollResult> {
    const url: string = `${resolveKimiOAuthHost(region)}/api/oauth/token`;
    const req: rcp.Request = new rcp.Request(
      url,
      'POST',
      this.buildOAuthHeaders(),
      encodeDeviceTokenPollBody(deviceCode, KIMI_CODE_OAUTH_CLIENT_ID)
    );
    let response: rcp.Response;
    try {
      response = await this.getOAuthSession().fetch(req);
    } catch (err) {
      const mapped: RemoteApiError = err instanceof RemoteApiError
        ? err
        : this.mapTransportError(err as BusinessError);
      return {
        status: 'error',
        slowDown: false,
        accessToken: '',
        refreshToken: '',
        expiresIn: 0,
        errorCode: 'network_error',
        message: mapped.message
      };
    }
    const text: string = response.toString() ?? '';
    return decodeDeviceTokenPollResponse(response.statusCode, text);
  }

  async exchangeOAuthTokenForSessionCookie(
    region: RelayRegion,
    request: RelayOAuthExchangeRequest
  ): Promise<string> {
    const url: string = RouteBuilder.buildRelayUrl('live_relay', region, '/auth/exchange');
    const headers: rcp.RequestHeaders = {};
    headers['Accept'] = 'application/json';
    headers['Content-Type'] = 'application/json';
    const payload: JsonMap = {
      'access_token': request.accessToken,
      'refresh_token': request.refreshToken,
      'expires_in': request.expiresIn
    };
    const req: rcp.Request = new rcp.Request(url, 'POST', headers, stringifyJson(payload));
    const exchangeSession: rcp.Session = this.openSession(15000);
    let response: rcp.Response;
    try {
      response = await exchangeSession.fetch(req);
    } catch (err) {
      throw this.mapTransportError(err as BusinessError);
    } finally {
      try {
        exchangeSession.close();
      } catch (_err) {
      }
    }
    const status: number = response.statusCode;
    if (status < 200 || status >= 300) {
      const bodyText: string = response.toString() ?? '';
      const map: JsonMap | undefined = parseJsonMap(bodyText);
      throw new RemoteApiError({
        message: extractOAuthErrorMessage(map, status),
        httpStatus: status,
        bizCode: status === 401 ? RemoteErrorCode.HTTP_UNAUTHORIZED : RemoteErrorCode.INVALID_RESPONSE,
        recoverable: status !== 401
      });
    }
    const sessionCookie: string = extractRelaySessionCookieFromHeaders(response.headers, response.cookies);
    if (sessionCookie.length === 0) {
      throw new RemoteApiError({
        message: '中转服务未返回有效的会话凭证，请重新登录。',
        httpStatus: status,
        bizCode: RemoteErrorCode.INVALID_RESPONSE,
        recoverable: true
      });
    }
    return sessionCookie;
  }
}
