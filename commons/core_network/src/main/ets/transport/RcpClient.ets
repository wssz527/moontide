import { rcp } from '@kit.RemoteCommunicationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import {
  ConnectionHealthState,
  RelayRegion,
  RemoteApiError,
  RemoteErrorCode,
  ValidationFieldError
} from '../models/ProtocolEnvelope';
import { DataSourceMode } from '../datasource/IRemoteDataSource';
import { extractCookieValue, IAuthCredentialProvider } from './AuthCredentialBridge';
import {
  getList,
  getNumber,
  getOptionalNumber,
  getRaw,
  getString,
  JsonList,
  JsonMap,
  JsonRaw,
  parseJsonMap,
  parseJsonRaw,
  stringifyJson
} from './JsonCodec';
import { RELAY_COOKIE_NAME, RouteBuilder } from './RouteBuilder';

const LOG_DOMAIN: number = 0x0000;
const LOG_TAG: string = 'KimiRcpClient';

export type HttpVerb = 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE';

export interface RcpHealthObserver {
  onHttpHealthSignal(state: ConnectionHealthState, reason?: string): void;
}

export interface RcpRequestContext {
  mode: DataSourceMode;
  region: RelayRegion;
  timeoutMs?: number;
  allowEmpty204?: boolean;
  suppressHealthSignals?: boolean;
  binaryResponse?: 'file' | 'media' | 'export';
  requireOriginalFile?: boolean;
  isCurrent?: () => boolean;
}

export interface EnvelopeOutcome {
  data: JsonRaw;
  requestId: string;
}

export interface RcpFileRange {
  bytes: ArrayBuffer;
  size: number;
  truncated: boolean;
  mime: string;
  etag: string;
}

export function isPreviewMediaMime(mime: string): boolean {
  const normalized: string = mime.split(';')[0].trim().toLowerCase();
  return (normalized.startsWith('image/') && normalized !== 'image/svg+xml') || normalized === 'application/pdf';
}

function isRelayRewritableTextMime(mime: string): boolean {
  const normalized: string = mime.split(';')[0].trim().toLowerCase();
  return /^(?:text\/(?:html|css|(?:x-)?javascript|ecmascript)|application\/(?:xhtml\+xml|(?:x-)?javascript|ecmascript))$/.test(normalized);
}

function responseHeader(headers: rcp.ResponseHeaders, name: string): string {
  const key: string | undefined = Object.keys(headers).find((candidate: string): boolean => candidate.toLowerCase() === name);
  const value: string | string[] | undefined = key === undefined ? undefined : headers[key];
  return (Array.isArray(value) ? value[0] : value) ?? '';
}

let requestSeq: number = 0;

function generateRequestId(): string {
  requestSeq += 1;
  const ts: string = Date.now().toString(36).toUpperCase();
  const seq: string = requestSeq.toString(36).toUpperCase().padStart(4, '0');
  return `HM${ts}${seq}`;
}

function parseValidationDetails(rawDetails: JsonList): ValidationFieldError[] {
  const result: ValidationFieldError[] = [];
  for (let i: number = 0; i < rawDetails.length; i++) {
    const item: JsonRaw = rawDetails[i];
    if (item !== null && item !== undefined && typeof item === 'object' && !Array.isArray(item)) {
      const m: JsonMap = item as JsonMap;
      const path: string = getString(m, 'path');
      const message: string = getString(m, 'message');
      if (path.length > 0 || message.length > 0) {
        result.push({ path: path, message: message });
      }
    }
  }
  return result;
}

export class RcpClient {
  private session: rcp.Session | undefined = undefined;
  private credentials: IAuthCredentialProvider;
  private healthObserver: RcpHealthObserver | undefined;

  constructor(credentials: IAuthCredentialProvider, healthObserver?: RcpHealthObserver) {
    this.credentials = credentials;
    this.healthObserver = healthObserver;
  }

  setCredentialProvider(credentials: IAuthCredentialProvider): void {
    this.credentials = credentials;
  }

  setHealthObserver(observer: RcpHealthObserver | undefined): void {
    this.healthObserver = observer;
  }

  private getSession(): rcp.Session {
    if (this.session === undefined) {
      const config: rcp.SessionConfiguration = {
        requestConfiguration: {
          transfer: {
            timeout: {
              connectMs: 12000,
              transferMs: 30000
            }
          }
        }
      };
      this.session = rcp.createSession(config);
    }
    return this.session;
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

  private buildHeaders(
    ctx: RcpRequestContext,
    contentType?: string,
    includeAcceptJson: boolean = true
  ): rcp.RequestHeaders {
    const headers: rcp.RequestHeaders = {};
    headers['x-request-id'] = generateRequestId();
    if (includeAcceptJson) {
      headers['accept'] = 'application/json';
    }
    if (contentType !== undefined && contentType.length > 0) {
      headers['content-type'] = contentType;
    }
    if (ctx.mode === 'live_relay') {
      const cookieVal: string = this.credentials.getRelayCookie(ctx.region);
      if (cookieVal.length > 0) {
        headers['cookie'] = `${RELAY_COOKIE_NAME}=${cookieVal}`;
      }
    } else if (ctx.mode === 'live_local') {
      const token: string = this.credentials.getLocalBearerToken();
      if (token.length > 0) {
        headers['authorization'] = `Bearer ${token}`;
      }
    }
    return headers;
  }

  private buildRequestConfig(timeoutMs?: number): rcp.Configuration | undefined {
    if (timeoutMs === undefined || timeoutMs <= 0) {
      return undefined;
    }
    return {
      transfer: {
        timeout: {
          connectMs: Math.min(timeoutMs, 15000),
          transferMs: timeoutMs
        }
      }
    };
  }

  private async captureResponseCookie(response: rcp.Response, region: RelayRegion, accountId?: string): Promise<void> {
    let foundCookie: string = '';
    if (response.cookies !== undefined) {
      for (let i: number = 0; i < response.cookies.length; i++) {
        const c: rcp.ResponseCookie = response.cookies[i];
        const val: string = c.value ?? '';
        if (c.name === RELAY_COOKIE_NAME && val.length > 0) {
          foundCookie = val;
          break;
        }
      }
    }
    if (foundCookie.length === 0) {
      const setCookieRaw: string | string[] | undefined = response.headers['set-cookie'];
      if (typeof setCookieRaw === 'string') {
        foundCookie = extractCookieValue(setCookieRaw, RELAY_COOKIE_NAME);
      } else if (Array.isArray(setCookieRaw)) {
        for (let i: number = 0; i < setCookieRaw.length; i++) {
          const val: string = extractCookieValue(setCookieRaw[i], RELAY_COOKIE_NAME);
          if (val.length > 0) {
            foundCookie = val;
            break;
          }
        }
      }
    }
    if (foundCookie.length > 0) {
      await this.credentials.setRelayCookie(region, foundCookie, accountId);
    }
  }

  private emitHealth(state: ConnectionHealthState, reason?: string): void {
    if (this.healthObserver !== undefined) {
      this.healthObserver.onHttpHealthSignal(state, reason);
    }
  }

  private mapHttpFailure(status: number, bodyText: string, url: string, relayAuth: boolean = false, suppressHealth: boolean = false): RemoteApiError {
    const bodyMap: JsonMap | undefined = parseJsonMap(bodyText);
    const bizCode: number = bodyMap !== undefined ? getNumber(bodyMap, 'code', status) : status;
    const msg: string = bodyMap !== undefined
      ? (getString(bodyMap, 'msg') || getString(bodyMap, 'message') || `HTTP ${status}`)
      : `HTTP ${status}`;
    const reqId: string = bodyMap !== undefined ? getString(bodyMap, 'request_id') : '';
    const details: ValidationFieldError[] = bodyMap !== undefined
      ? parseValidationDetails(getList(bodyMap, 'details'))
      : [];
    const rawData: JsonRaw = bodyMap !== undefined ? getRaw(bodyMap, 'data') : undefined;
    const rawDataJson: string = rawData !== undefined && rawData !== null ? stringifyJson(rawData) : '';

    if (relayAuth && status === 401) {
      if (!suppressHealth) {
        this.emitHealth(ConnectionHealthState.AUTH_EXPIRED, '中转登录凭证已失效，请重新登录。');
      }
      return new RemoteApiError({
        message: msg,
        httpStatus: 401,
        bizCode: RemoteErrorCode.HTTP_UNAUTHORIZED,
        requestId: reqId,
        recoverable: false,
        details: details,
        rawDataJson: rawDataJson
      });
    }
    if (status === 502 || status === 503 || status === 504) {
      if (!suppressHealth && !relayAuth && !RouteBuilder.isSshProxyUrl(url)) {
        this.emitHealth(ConnectionHealthState.HOST_SLEEPING, `宿主机休眠或暂不可达 (HTTP ${status})`);
      }
      return new RemoteApiError({
        message: `目标电脑休眠或离线 (HTTP ${status})`,
        httpStatus: status,
        bizCode: status === 504
          ? RemoteErrorCode.HTTP_GATEWAY_TIMEOUT
          : (status === 502 ? RemoteErrorCode.HTTP_BAD_GATEWAY : RemoteErrorCode.HTTP_SERVICE_UNAVAILABLE),
        requestId: reqId,
        recoverable: true,
        retryAfterMs: 3000,
        details: details,
        rawDataJson: rawDataJson
      });
    }
    if (status === 429 || bizCode === RemoteErrorCode.AUTH_BAN || bizCode === RemoteErrorCode.TOO_MANY_FS_WATCHES) {
      if (!suppressHealth && !RouteBuilder.isSshProxyUrl(url)) {
        this.emitHealth(ConnectionHealthState.RATE_LIMITED, '请求过于频繁，请稍后再试。');
      }
      return new RemoteApiError({
        message: msg,
        httpStatus: status,
        bizCode: status === 429 ? RemoteErrorCode.HTTP_RATE_LIMITED : bizCode,
        requestId: reqId,
        recoverable: true,
        retryAfterMs: 10000,
        details: details,
        rawDataJson: rawDataJson
      });
    }
    return new RemoteApiError({
      message: msg,
      httpStatus: status,
      bizCode: bizCode,
      requestId: reqId,
      recoverable: status >= 500,
      details: details,
      rawDataJson: rawDataJson
    });
  }

  private mapTransportError(bizErr: BusinessError): RemoteApiError {
    const code: number = bizErr.code ?? -1;
    const msg: string = bizErr.message !== undefined && bizErr.message.length > 0
      ? bizErr.message
      : '网络请求失败，请检查网络连接。';
    hilog.warn(LOG_DOMAIN, LOG_TAG, 'RCP transport error code=%{public}d', code);
    return new RemoteApiError({
      message: msg,
      httpStatus: 0,
      bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE,
      recoverable: true
    });
  }

  private async executeRequest(request: rcp.Request): Promise<rcp.Response> {
    try {
      return await this.getSession().fetch(request);
    } catch (err) {
      throw this.mapTransportError(err as BusinessError);
    }
  }

  private staleRequestError(): RemoteApiError {
    return new RemoteApiError({
      message: '远程账号或目标已切换。',
      bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE,
      recoverable: false
    });
  }

  private requireCurrent(ctx: RcpRequestContext): void {
    if (ctx.isCurrent !== undefined && !ctx.isCurrent()) {
      throw this.staleRequestError();
    }
  }

  private requireRelayCredential(ctx: RcpRequestContext): void {
    this.requireCurrent(ctx);
    if (ctx.mode === 'live_relay' && this.credentials.getRelayCookie(ctx.region).length === 0) {
      throw new RemoteApiError({
        message: '请先登录中转账号。',
        bizCode: RemoteErrorCode.UNAUTHORIZED,
        recoverable: false
      });
    }
  }

  async requestRelayRaw(
    method: HttpVerb,
    url: string,
    ctx: RcpRequestContext,
    bodyJson?: string
  ): Promise<JsonRaw> {
    const relayAuth: boolean = ctx.mode === 'live_relay';
    const exchange: boolean = relayAuth && method === 'POST' && url.endsWith('/auth/exchange');
    const logout: boolean = relayAuth && method === 'POST' && url.endsWith('/auth/logout');
    const accountId: string | undefined = relayAuth ? this.credentials.getRelayAccountId?.(ctx.region) : undefined;
    const sentCookie: string = relayAuth && accountId === undefined ? this.credentials.getRelayCookie(ctx.region) : '';
    if (!exchange) {
      this.requireRelayCredential(ctx);
    }
    const hasBody: boolean = bodyJson !== undefined && bodyJson.length > 0;
    const headers: rcp.RequestHeaders = this.buildHeaders(
      ctx,
      hasBody ? 'application/json' : undefined,
      true
    );
    const req: rcp.Request = new rcp.Request(
      url,
      method,
      headers,
      hasBody ? bodyJson : undefined,
      undefined,
      undefined,
      this.buildRequestConfig(ctx.timeoutMs)
    );
    const response: rcp.Response = await this.executeRequest(req);
    this.requireCurrent(ctx);
    if (relayAuth) {
      const currentAccountId: string | undefined = this.credentials.getRelayAccountId?.(ctx.region);
      const stale: boolean = accountId === undefined && currentAccountId === undefined
        ? sentCookie !== this.credentials.getRelayCookie(ctx.region)
        : accountId !== currentAccountId;
      if (stale) {
        throw this.staleRequestError();
      }
    }
    const status: number = response.statusCode;
    const text: string = response.toString() ?? '';
    if (status < 200 || status >= 300) {
      throw this.mapHttpFailure(status, text, url, relayAuth && !exchange && !logout);
    }
    if (relayAuth && !logout) {
      await this.captureResponseCookie(response, ctx.region, accountId);
      if (!exchange && accountId !== undefined && accountId !== this.credentials.getRelayAccountId?.(ctx.region)) {
        throw this.staleRequestError();
      }
    }
    if (status === 204 || text.trim().length === 0) {
      return null;
    }
    return parseJsonRaw(text);
  }

  async requestDeviceEnvelope(
    method: HttpVerb,
    url: string,
    ctx: RcpRequestContext,
    bodyJson?: string
  ): Promise<EnvelopeOutcome> {
    this.requireRelayCredential(ctx);
    const json: string | undefined = bodyJson ??
      (method === 'POST' || method === 'PUT' || method === 'PATCH' ? '{}' : undefined);
    const hasBody: boolean = json !== undefined && json.length > 0;
    const headers: rcp.RequestHeaders = this.buildHeaders(
      ctx,
      hasBody ? 'application/json' : undefined,
      true
    );
    const req: rcp.Request = new rcp.Request(
      url,
      method,
      headers,
      hasBody ? json : undefined,
      undefined,
      undefined,
      this.buildRequestConfig(ctx.timeoutMs)
    );
    const response: rcp.Response = await this.executeRequest(req);
    this.requireCurrent(ctx);
    const status: number = response.statusCode;
    const text: string = response.toString() ?? '';
    if (status < 200 || status >= 300) {
      throw this.mapHttpFailure(status, text, url, false, ctx.suppressHealthSignals === true);
    }
    if (ctx.allowEmpty204 === true && (status === 204 || text.trim().length === 0)) {
      return { data: null, requestId: '' };
    }
    return this.unwrapEnvelopeText(status, text, url, ctx.suppressHealthSignals === true);
  }

  async uploadMultipart(
    url: string,
    fileName: string,
    mimeType: string,
    content: ArrayBuffer,
    ctx: RcpRequestContext
  ): Promise<EnvelopeOutcome> {
    this.requireRelayCredential(ctx);
    const headers: rcp.RequestHeaders = this.buildHeaders(ctx, undefined, true);
    const fileField: rcp.FormFieldFileValue = {
      contentType: mimeType.length > 0 ? mimeType : 'application/octet-stream',
      remoteFileName: fileName.length > 0 ? fileName : 'upload.bin',
      contentOrPath: {
        content: content
      }
    };
    const formFields: rcp.MultipartFormFields = {
      'file': fileField
    };
    if (fileName.length > 0) {
      formFields['name'] = fileName;
    }
    const form: rcp.MultipartForm = new rcp.MultipartForm(formFields);
    const req: rcp.Request = new rcp.Request(
      url,
      'POST',
      headers,
      form,
      undefined,
      undefined,
      this.buildRequestConfig(ctx.timeoutMs ?? 60000)
    );
    const response: rcp.Response = await this.executeRequest(req);
    this.requireCurrent(ctx);
    const status: number = response.statusCode;
    const text: string = response.toString() ?? '';
    if (status < 200 || status >= 300) {
      throw this.mapHttpFailure(status, text, url, false, ctx.suppressHealthSignals === true);
    }
    return this.unwrapEnvelopeText(status, text, url, ctx.suppressHealthSignals === true);
  }

  async downloadBinary(
    method: HttpVerb,
    url: string,
    ctx: RcpRequestContext,
    bodyJson?: string
  ): Promise<ArrayBuffer> {
    this.requireRelayCredential(ctx);
    const hasBody: boolean = bodyJson !== undefined && bodyJson.length > 0;
    const headers: rcp.RequestHeaders = this.buildHeaders(
      ctx,
      hasBody ? 'application/json' : undefined,
      false
    );
    const req: rcp.Request = new rcp.Request(
      url,
      method,
      headers,
      hasBody ? bodyJson : undefined,
      undefined,
      undefined,
      this.buildRequestConfig(ctx.timeoutMs ?? 60000)
    );
    const response: rcp.Response = await this.executeRequest(req);
    this.requireCurrent(ctx);
    const status: number = response.statusCode;
    if (status < 200 || status >= 300) {
      const errText: string = response.toString() ?? '';
      throw this.mapHttpFailure(status, errText, url, false, ctx.suppressHealthSignals === true);
    }
    const mediaType: string = responseHeader(response.headers, 'content-type').trim().toLowerCase();
    if (ctx.requireOriginalFile === true && ctx.mode === 'live_relay' && isRelayRewritableTextMime(mediaType)) {
      throw new RemoteApiError({
        message: '公网连接无法获取原始文件。', bizCode: RemoteErrorCode.ORIGINAL_FILE_UNAVAILABLE, recoverable: false
      });
    }
    if (ctx.binaryResponse !== 'file' && /^(application\/(?:[^;]+\+)?json)(?:;|$)/.test(mediaType)) {
      const text: string = response.toString() ?? '';
      const payload: JsonMap | undefined = parseJsonMap(text);
      const code: number | undefined = getOptionalNumber(payload, 'code');
      const message: string = getString(payload, 'msg') || getString(payload, 'message');
      if (code !== undefined && code !== RemoteErrorCode.OK && message.length > 0) {
        this.unwrapEnvelopeText(status, text, url, ctx.suppressHealthSignals === true);
      }
      if (ctx.binaryResponse === 'export' || ctx.binaryResponse === 'media') {
        throw this.invalidResponse(status);
      }
    }
    if (response.body === undefined ||
      (response.body.byteLength === 0 && (ctx.binaryResponse === 'export' || ctx.binaryResponse === 'media'))) {
      throw this.invalidResponse(status);
    }
    return response.body;
  }

  async readFileRange(url: string, ctx: RcpRequestContext, offset: number, length: number,
    skipMediaBody: boolean = false): Promise<RcpFileRange> {
    this.requireRelayCredential(ctx);
    const lastByte: number = offset + length - 1;
    const headers: rcp.RequestHeaders = this.buildHeaders(ctx, undefined, false);
    headers['accept-encoding'] = 'identity';
    const session: rcp.Session = this.getSession();
    const chunks: Uint8Array[] = [];
    let received: number = 0;
    let status: number = 0;
    let responseHeaders: rcp.ResponseHeaders = {};
    let clipped: boolean = false;
    let skippedMedia: boolean = false;
    const abortMedia = (): void => {
      if (skipMediaBody && !skippedMedia && (status === 200 || status === 206) &&
        isPreviewMediaMime(responseHeader(responseHeaders, 'content-type').split(';')[0].trim())) {
        skippedMedia = true;
        session.cancel(request);
      }
    };
    const config: rcp.Configuration = this.buildRequestConfig(ctx.timeoutMs ?? 30000) ?? {};
    config.tracing = {
      httpEventsHandler: {
        onStatusCodeReceive: (value: number): void => {
          status = value;
          abortMedia();
        },
        onHeaderReceive: (value: rcp.ResponseHeaders): void => {
          responseHeaders = value;
          abortMedia();
        },
        onDataReceive: (data: ArrayBuffer): void => {
          if (clipped || skippedMedia) {
            return;
          }
          const limit: number = status >= 400 ? 16 * 1024 : length;
          const take: number = Math.min(data.byteLength, limit - received);
          if (take > 0) {
            chunks.push(new Uint8Array(take === data.byteLength ? data : data.slice(0, take)));
            received += take;
          }
          if (take < data.byteLength) {
            clipped = true;
            session.cancel(request);
          }
        }
      }
    };
    const range: rcp.TransferRange = { from: offset, to: lastByte };
    const request: rcp.Request = new rcp.Request(url, 'GET', headers, undefined, undefined, range, config);
    let response: rcp.Response | undefined;
    try {
      response = await session.fetch(request);
    } catch (error) {
      this.requireCurrent(ctx);
      if ((!clipped && !skippedMedia) || status === 0) {
        throw this.mapTransportError(error as BusinessError);
      }
    }
    this.requireCurrent(ctx);
    if (response !== undefined) {
      status = response.statusCode;
      responseHeaders = response.headers;
    }
    const data: ArrayBuffer = new ArrayBuffer(received);
    const bytes: Uint8Array = new Uint8Array(data);
    let writeOffset: number = 0;
    for (const chunk of chunks) {
      bytes.set(chunk, writeOffset);
      writeOffset += chunk.byteLength;
    }
    const mime: string = responseHeader(responseHeaders, 'content-type').split(';')[0].trim();
    const etag: string = responseHeader(responseHeaders, 'etag');
    const contentRange: string = responseHeader(responseHeaders, 'content-range');
    if (status === 416) {
      const unsatisfied: RegExpExecArray | null = /^bytes \*\/(\d+)$/i.exec(contentRange);
      const size: number = unsatisfied === null ? -1 : Number(unsatisfied[1]);
      if (Number.isSafeInteger(size) && size >= 0 && offset >= size) {
        return { bytes: new ArrayBuffer(0), size: size, truncated: false, mime: mime, etag: etag };
      }
    }
    if (status < 200 || status >= 300) {
      const detail: string = response?.toString() || util.TextDecoder.create('utf-8').decodeToString(bytes);
      throw this.mapHttpFailure(status, detail, url, false, ctx.suppressHealthSignals === true);
    }
    if (skippedMedia) {
      const total: RegExpExecArray | null = /^bytes \d+-\d+\/(\d+)$/i.exec(contentRange);
      const size: number = status === 206 ? Number(total?.[1] ?? 0) : Number(responseHeader(responseHeaders, 'content-length'));
      return { bytes: data, size: Number.isSafeInteger(size) && size >= 0 ? size : 0, truncated: false, mime: mime, etag: etag };
    }
    if (status === 206) {
      const parsed: RegExpExecArray | null = /^bytes (\d+)-(\d+)\/(\d+|\*)$/i.exec(contentRange);
      const rangeEnd: number = Number(parsed?.[2]);
      if (parsed === null || Number(parsed[1]) !== offset || !Number.isSafeInteger(rangeEnd) ||
        rangeEnd < offset || rangeEnd > lastByte) {
        throw this.invalidResponse(status);
      }
      if (ctx.mode === 'live_relay' && skipMediaBody && offset === 0 && isRelayRewritableTextMime(mime)) {
        const expectedLength: number = rangeEnd + 1;
        if (received >= expectedLength) {
          const size: number = parsed[3] === '*' ? Math.max(expectedLength, received) : Number(parsed[3]);
          if (!Number.isSafeInteger(size) || size < expectedLength) {
            throw this.invalidResponse(status);
          }
          const truncated: boolean = clipped || (parsed[3] === '*' ? received === length : expectedLength < size);
          return { bytes: data, size: size, truncated: truncated, mime: mime, etag: etag };
        }
      }
      if (rangeEnd !== offset + received - 1 || received === 0 || clipped) {
        throw this.invalidResponse(status);
      }
      const end: number = offset + received;
      const size: number = parsed[3] === '*' ? end : Number(parsed[3]);
      if (!Number.isSafeInteger(size) || size < end) {
        throw this.invalidResponse(status);
      }
      const truncated: boolean = parsed[3] === '*' ? received === length : end < size;
      return { bytes: data, size: size, truncated: truncated, mime: mime, etag: etag };
    }
    if (offset !== 0) {
      throw this.invalidResponse(status);
    }
    const contentLength: number = Number(responseHeader(responseHeaders, 'content-length'));
    const knownSize: number = Number.isSafeInteger(contentLength) && contentLength > 0 ? contentLength : 0;
    const size: number = Math.max(received + (clipped ? 1 : 0), knownSize);
    return { bytes: data, size: size, truncated: size > received, mime: mime, etag: etag };
  }

  private invalidResponse(status: number): RemoteApiError {
    return new RemoteApiError({
      message: '远端响应缺少有效的协议数据。',
      httpStatus: status,
      bizCode: RemoteErrorCode.INVALID_RESPONSE,
      recoverable: true
    });
  }

  private unwrapEnvelopeText(status: number, text: string, url: string, suppressHealth: boolean): EnvelopeOutcome {
    const env: JsonMap | undefined = parseJsonMap(text);
    if (env === undefined) {
      throw this.invalidResponse(status);
    }
    if (getRaw(env, 'code') === undefined && /\/(?:openapi\.json|asyncapi\.json|healthz)(?:\?|$)/.test(url)) {
      return { data: env, requestId: '' };
    }
    const bizCode: number | undefined = getOptionalNumber(env, 'code');
    if (bizCode === undefined || !Number.isInteger(bizCode)) {
      throw this.invalidResponse(status);
    }
    const requestId: string = getString(env, 'request_id');
    const data: JsonRaw = getRaw(env, 'data');
    if (bizCode === RemoteErrorCode.OK) {
      return { data: data ?? null, requestId: requestId };
    }
    const msg: string = getString(env, 'msg') || getString(env, 'message') || `Error ${bizCode}`;
    const details: ValidationFieldError[] = parseValidationDetails(getList(env, 'details'));
    const rawDataJson: string = data !== undefined && data !== null ? stringifyJson(data) : '';
    if (bizCode === RemoteErrorCode.AUTH_BAN || bizCode === RemoteErrorCode.TOO_MANY_FS_WATCHES) {
      if (!suppressHealth && !RouteBuilder.isSshProxyUrl(url)) {
        this.emitHealth(ConnectionHealthState.RATE_LIMITED, '请求过于频繁，请稍后再试。');
      }
    }
    throw new RemoteApiError({
      message: msg,
      httpStatus: status,
      bizCode: bizCode,
      requestId: requestId,
      recoverable: bizCode !== RemoteErrorCode.UNAUTHORIZED,
      details: details,
      rawDataJson: rawDataJson
    });
  }
}
