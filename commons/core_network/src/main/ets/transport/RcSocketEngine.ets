import { webSocket } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  ConnectionHealthState,
  RelayRegion,
  RemoteApiError,
  RemoteErrorCode
} from '../models/ProtocolEnvelope';
import {
  WsClientFrame,
  WsEventListener,
  WsItemDeltaFrame,
  WsResponseFrame,
  WsServerFrame,
  WsSubscribeCommand,
  WsTaskOutputFrame,
  WsTaskWatchCommand,
  WsTurnsFrame
} from '../models/WsProtocolFrames';
import { DataSourceMode } from '../datasource/IRemoteDataSource';
import { IAuthCredentialProvider } from './AuthCredentialBridge';
import { decodeLegacyResyncSessions, decodeWsFrame, encodeLegacyWsHello, encodeWsClientFrame, readWsEnvelope } from './LiveWsDecoder';
import { getString, JsonMap } from './JsonCodec';
import { RELAY_COOKIE_NAME, RouteBuilder } from './RouteBuilder';
import { trimTaskOutput, utf8ByteLength } from './TaskOutputCursor';

const LOG_DOMAIN: number = 0x0000;
const LOG_TAG: string = 'KimiRcSocket';

const DEAD_LINK_TIMEOUT_MS: number = 25000;
const WATCHDOG_INTERVAL_MS: number = 5000;
const FRAME_BATCH_INTERVAL_MS: number = 16;
const LEGACY_HELLO_GRACE_MS: number = 500;
const LEGACY_HELLO_ACK_MS: number = 1000;
const COMMAND_TIMEOUT_MS: number = 15000;
const BACKOFF_SCHEDULE_MS: number[] = [2000, 4000, 8000, 16000, 30000];

export interface RcSocketConnectionSpec {
  mode: DataSourceMode;
  region: RelayRegion;
  deviceId: string;
  localBaseUrl: string;
  hostId?: string;
  expectLegacyHello?: boolean;
}

export interface RcSocketStateObserver {
  onSocketHealthChanged(state: ConnectionHealthState, reason?: string): void;
  onSocketReconnected(): void;
  onSocketHandshakeRejected?(status: number): void;
  onLegacySessionResync?(sessionId: string, agentIds: string[]): Promise<WsTurnsFrame[]>;
  onTaskListeningChanged?(): void;
}

export type TaskProtocolSupport = 'unknown' | 'supported' | 'unsupported';
export type TaskWatchState = 'inactive' | 'registering' | 'confirmed' | 'failed';

interface PendingCommand {
  acknowledge?: () => void;
  resolve: (frame: WsResponseFrame) => void;
  reject: (err: RemoteApiError) => void;
  timerId: number;
}

interface SessionSubscription {
  refs: number;
  readyGeneration: number;
  taskSyncGeneration: number;
  pending?: Promise<void>;
}

interface TrackedTaskWatch {
  sessionId: string;
  agentId: string;
  taskId: string;
  sinceOffset?: number;
  tailBytes?: number;
  generation: number;
  state: TaskWatchState;
  canReplay: boolean;
}

let wsCommandSeq: number = 0;

function nextWsRequestId(): string {
  wsCommandSeq += 1;
  return `ws_${Date.now().toString(36)}_${wsCommandSeq.toString(36)}`;
}

function decodeBinaryMessage(buf: ArrayBuffer): string {
  const decoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
  return decoder.decodeToString(new Uint8Array(buf));
}

export class RcSocketEngine {
  private credentials: IAuthCredentialProvider;
  private observer: RcSocketStateObserver | undefined;
  private socket: webSocket.WebSocket | undefined = undefined;
  private spec: RcSocketConnectionSpec | undefined = undefined;
  private listeners: WsEventListener[] = [];

  private connected: boolean = false;
  private legacyProtocol: boolean = false;
  private taskWatchUnsupported: boolean = false;
  private protocolReady: boolean = false;
  private helloTimer: number = -1;
  private readonly clientId: string = `kimi-harmony-${nextWsRequestId()}`;
  private connecting: boolean = false;
  private manuallyStopped: boolean = false;
  private hasEverOpened: boolean = false;
  private generation: number = 0;
  private lastInboundAt: number = 0;
  private connectStartedAt: number = 0;
  private reconnectAttempt: number = 0;

  private watchdogTimer: number = -1;
  private reconnectTimer: number = -1;
  private batchTimer: number = -1;

  private readonly pendingCommands: Map<string, PendingCommand> = new Map<string, PendingCommand>();
  private readonly subscriptions: Map<string, Map<string, SessionSubscription>> = new Map<string, Map<string, SessionSubscription>>();
  private readonly legacyResyncs: Map<string, number> = new Map<string, number>();
  private readonly legacyResyncAttempts: Map<string, number> = new Map<string, number>();
  private readonly taskWatches: Map<string, TrackedTaskWatch> = new Map<string, TrackedTaskWatch>();
  private readonly deltaQueue: Map<string, WsItemDeltaFrame> = new Map<string, WsItemDeltaFrame>();
  private readonly deltaOrder: string[] = [];

  constructor(credentials: IAuthCredentialProvider, observer?: RcSocketStateObserver) {
    this.credentials = credentials;
    this.observer = observer;
  }

  setCredentialProvider(credentials: IAuthCredentialProvider): void {
    this.credentials = credentials;
  }

  setObserver(observer: RcSocketStateObserver | undefined): void {
    this.observer = observer;
  }

  addListener(listener: WsEventListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  removeListener(listener: WsEventListener): void {
    const idx: number = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  isConnected(): boolean {
    return this.connected && this.protocolReady;
  }

  isConnecting(): boolean {
    return this.connecting || (this.connected && !this.protocolReady);
  }

  getTaskProtocolSupport(): TaskProtocolSupport {
    if (this.legacyProtocol || this.taskWatchUnsupported) {
      return 'unsupported';
    }
    return this.isConnected() ? 'supported' : 'unknown';
  }

  hasConfirmedTasks(sessionId: string, agentId: string): boolean {
    const subscription: SessionSubscription | undefined = this.subscriptions.get(sessionId)?.get(agentId);
    return this.isConnected() && subscription?.readyGeneration === this.generation &&
      subscription?.taskSyncGeneration === this.generation;
  }

  getTaskWatchState(sessionId: string, agentId: string): TaskWatchState {
    let state: TaskWatchState = 'inactive';
    for (const watch of this.taskWatches.values()) {
      if (watch.sessionId !== sessionId || watch.agentId !== agentId) {
        continue;
      }
      const current: TaskWatchState = watch.generation === this.generation && this.isConnected()
        ? watch.state : (watch.canReplay ? 'registering' : 'failed');
      if (current === 'failed') {
        return 'failed';
      }
      if (state !== 'registering') {
        state = current;
      }
    }
    return state;
  }

  connect(spec: RcSocketConnectionSpec): void {
    const hostId: string = (spec.hostId ?? '').trim();
    const sameTarget: boolean = this.spec !== undefined &&
      this.spec.mode === spec.mode &&
      this.spec.region === spec.region &&
      this.spec.deviceId === spec.deviceId &&
      this.spec.localBaseUrl === spec.localBaseUrl &&
      this.spec.hostId === hostId;

    if (sameTarget && (this.connected || this.connecting || this.reconnectTimer >= 0) && !this.manuallyStopped) {
      return;
    }

    const replacingTarget: boolean = this.spec !== undefined && !sameTarget;
    this.spec = {
      mode: spec.mode,
      region: spec.region,
      deviceId: spec.deviceId,
      localBaseUrl: spec.localBaseUrl,
      hostId: hostId,
      expectLegacyHello: spec.expectLegacyHello
    };
    this.manuallyStopped = false;
    this.reconnectAttempt = 0;
    if (replacingTarget) {
      this.subscriptions.clear();
      this.taskWatches.clear();
      this.deltaQueue.clear();
      this.deltaOrder.length = 0;
      this.hasEverOpened = false;
    }
    this.openSocketNow(sameTarget && this.hasEverOpened);
  }

  disconnect(clearTrackedSubscriptions: boolean = false): void {
    this.manuallyStopped = true;
    this.generation += 1;
    this.legacyResyncs.clear();
    this.legacyResyncAttempts.clear();
    this.clearReconnectTimer();
    this.stopWatchdog();
    this.clearHelloTimer();
    this.protocolReady = false;
    if (clearTrackedSubscriptions) {
      this.deltaQueue.clear();
      this.deltaOrder.length = 0;
    }
    this.flushDeltaBuffer();
    this.teardownSocket(true);
    this.rejectAllPendingCommands('WebSocket disconnected');
    if (clearTrackedSubscriptions) {
      this.subscriptions.clear();
      this.taskWatches.clear();
      this.spec = undefined;
      this.hasEverOpened = false;
    }
    this.connected = false;
    this.connecting = false;
  }

  notifyAppForeground(): boolean {
    if (this.spec === undefined || this.manuallyStopped) {
      return false;
    }
    this.reconnectAttempt = 0;
    const now: number = Date.now();
    if (this.connected && now - this.lastInboundAt < DEAD_LINK_TIMEOUT_MS) {
      return this.protocolReady;
    }
    if (!this.connecting || now - this.connectStartedAt >= DEAD_LINK_TIMEOUT_MS) {
      this.openSocketNow(this.hasEverOpened);
    }
    return false;
  }

  async subscribeSession(sessionId: string, agentIds?: string[]): Promise<void> {
    const normalizedAgents: string[] = this.normalizeAgents(agentIds);
    let agents: Map<string, SessionSubscription> | undefined = this.subscriptions.get(sessionId);
    if (agents === undefined) {
      agents = new Map<string, SessionSubscription>();
      this.subscriptions.set(sessionId, agents);
    }
    const entries: SessionSubscription[] = [];
    for (let i: number = 0; i < normalizedAgents.length; i++) {
      const id: string = normalizedAgents[i];
      let entry: SessionSubscription | undefined = agents.get(id);
      if (entry === undefined) {
        entry = { refs: 0, readyGeneration: -1, taskSyncGeneration: -1 };
        agents.set(id, entry);
      }
      entry.refs += 1;
      entries.push(entry);
    }
    if (!this.isConnected()) {
      if (this.spec !== undefined && !this.connected && !this.connecting && !this.manuallyStopped &&
        this.reconnectTimer < 0) {
        this.openSocketNow(this.hasEverOpened);
      }
      return;
    }
    try {
      await this.sendSubscription(sessionId, normalizedAgents, this.generation);
    } catch (err) {
      for (let i: number = 0; i < normalizedAgents.length; i++) {
        if (this.subscriptions.get(sessionId)?.get(normalizedAgents[i]) === entries[i]) {
          this.releaseSubscription(sessionId, normalizedAgents[i]);
        }
      }
      throw err as Error;
    }
  }

  private normalizeAgents(agentIds?: string[]): string[] {
    return agentIds !== undefined && agentIds.length > 0 ? Array.from(new Set<string>(agentIds)) : ['main'];
  }

  private sendSubscription(sessionId: string, ids: string[], gen: number): Promise<void> {
    const map: Map<string, SessionSubscription> | undefined = this.subscriptions.get(sessionId);
    const freshIds: string[] = [];
    const fresh: SessionSubscription[] = [];
    const waiting: Promise<void>[] = [];
    for (let i: number = 0; i < ids.length; i++) {
      const entry: SessionSubscription | undefined = map?.get(ids[i]);
      if (entry === undefined || entry.readyGeneration === gen) {
        continue;
      }
      if (entry.pending !== undefined) {
        waiting.push(entry.pending);
      } else {
        freshIds.push(ids[i]);
        fresh.push(entry);
      }
    }
    if (freshIds.length > 0) {
      const cmd: WsSubscribeCommand = {
        type: 'subscribe',
        requestId: nextWsRequestId(),
        sessionId: sessionId,
        agentIds: freshIds
      };
      const pending: Promise<void> = this.sendCommand(cmd, (): void => {
        let tasksAlreadySynced: boolean = false;
        for (let i: number = 0; i < fresh.length; i++) {
          fresh[i].readyGeneration = gen;
          tasksAlreadySynced ||= fresh[i].taskSyncGeneration === gen;
        }
        if (tasksAlreadySynced) {
          this.notifyTaskListeningChanged();
        }
      }).then((): void => {}).finally((): void => {
        for (let i: number = 0; i < fresh.length; i++) {
          if (fresh[i].pending === pending) {
            fresh[i].pending = undefined;
          }
        }
      });
      for (let i: number = 0; i < fresh.length; i++) {
        fresh[i].pending = pending;
      }
      waiting.push(pending);
    }
    return Promise.all(waiting).then((): void => {});
  }

  private releaseSubscription(sessionId: string, agentId: string): boolean {
    const agents: Map<string, SessionSubscription> | undefined = this.subscriptions.get(sessionId);
    const entry: SessionSubscription | undefined = agents?.get(agentId);
    if (agents === undefined || entry === undefined || --entry.refs > 0) {
      return false;
    }
    agents.delete(agentId);
    if (agents.size === 0) {
      this.subscriptions.delete(sessionId);
    }
    return true;
  }

  async unsubscribeSession(sessionId: string, agentIds?: string[]): Promise<void> {
    const session: Map<string, SessionSubscription> | undefined = this.subscriptions.get(sessionId);
    if (session === undefined) {
      return;
    }
    const ids: string[] = agentIds !== undefined && agentIds.length > 0
      ? this.normalizeAgents(agentIds) : Array.from(session.keys());
    const removed: string[] = ids.filter((id: string): boolean => this.releaseSubscription(sessionId, id));
    if (removed.length > 0 && this.isConnected()) {
      if (this.legacyProtocol && this.subscriptions.has(sessionId)) {
        await this.sendCommand({
          type: 'subscribe',
          requestId: nextWsRequestId(),
          sessionId: sessionId,
          agentIds: Array.from(session.keys())
        });
      } else {
        await this.sendCommand({
          type: 'unsubscribe',
          requestId: nextWsRequestId(),
          sessionId: sessionId,
          agentIds: removed
        });
      }
    }
  }

  clearSubscriptions(): void {
    const sessions: Array<[string, Map<string, SessionSubscription>]> = Array.from(this.subscriptions.entries());
    const watches: TrackedTaskWatch[] = Array.from(this.taskWatches.values());
    this.subscriptions.clear();
    this.taskWatches.clear();
    this.deltaQueue.clear();
    this.deltaOrder.length = 0;
    if (!this.isConnected()) {
      return;
    }
    for (let i: number = 0; i < sessions.length; i++) {
      const entry: [string, Map<string, SessionSubscription>] = sessions[i];
      void this.sendCommand({ type: 'unsubscribe', requestId: nextWsRequestId(), sessionId: entry[0],
        agentIds: Array.from(entry[1].keys()) }).catch(() => undefined);
    }
    for (let i: number = 0; i < watches.length; i++) {
      const watch: TrackedTaskWatch = watches[i];
      void this.unwatchTaskOutput(watch.sessionId, watch.agentId, watch.taskId).catch(() => undefined);
    }
  }

  private watchKey(sessionId: string, agentId: string, taskId: string): string {
    return `${encodeURIComponent(sessionId)}|${encodeURIComponent(agentId)}|${taskId}`;
  }

  async watchTaskOutput(
    sessionId: string,
    agentId: string,
    taskId: string,
    sinceOffset?: number,
    tailBytes?: number
  ): Promise<WsResponseFrame> {
    const key: string = this.watchKey(sessionId, agentId, taskId);
    const previous: TrackedTaskWatch | undefined = this.taskWatches.get(key);
    const watch: TrackedTaskWatch = {
      sessionId: sessionId,
      agentId: agentId,
      taskId: taskId,
      sinceOffset: previous?.sinceOffset ?? sinceOffset,
      tailBytes: tailBytes,
      state: 'registering',
      generation: this.generation,
      canReplay: previous?.canReplay ?? false
    };
    this.taskWatches.set(key, watch);
    return await this.sendWatch(key, watch, this.generation);
  }

  private async sendWatch(key: string, watch: TrackedTaskWatch, gen: number): Promise<WsResponseFrame> {
    watch.state = 'registering';
    watch.generation = gen;
    this.notifyTaskListeningChanged();
    const cmd: WsTaskWatchCommand = {
      type: 'task.watch',
      requestId: nextWsRequestId(),
      sessionId: watch.sessionId,
      agentId: watch.agentId,
      taskId: watch.taskId,
      sinceOffset: watch.sinceOffset,
      tailBytes: watch.tailBytes
    };
    try {
      const response: WsResponseFrame = await this.sendCommand(cmd, (): void => {
        if (this.taskWatches.get(key) === watch && gen === this.generation && this.isConnected()) {
          watch.state = 'confirmed';
          watch.canReplay = true;
          this.notifyTaskListeningChanged();
        }
      });
      if (this.taskWatches.get(key) !== watch || gen !== this.generation || !this.isConnected()) {
        throw new RemoteApiError({
          message: '任务输出订阅已释放、被取代或连接已中断。',
          bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE,
          recoverable: this.taskWatches.get(key) === watch
        });
      }
      return response;
    } catch (err) {
      if (this.taskWatches.get(key) === watch && gen === this.generation) {
        watch.state = 'failed';
        if (err instanceof RemoteApiError && err.bizCode === RemoteErrorCode.CAPABILITY_UNSUPPORTED) {
          this.taskWatchUnsupported = true;
        }
        this.notifyTaskListeningChanged();
      }
      throw err as Error;
    }
  }

  private acceptTaskOutput(frame: WsTaskOutputFrame): WsTaskOutputFrame | undefined {
    const key: string = this.watchKey(frame.sessionId, frame.agentId, frame.taskId);
    const watch: TrackedTaskWatch | undefined = this.taskWatches.get(key);
    if (watch === undefined || watch.state !== 'confirmed' || watch.generation !== this.generation ||
      !this.isConnected()) {
      return undefined;
    }
    const accepted: WsTaskOutputFrame | undefined = trimTaskOutput(frame, watch.sinceOffset ?? 0);
    if (accepted !== undefined) {
      watch.sinceOffset = accepted.offset + utf8ByteLength(accepted.text);
    }
    return accepted;
  }

  async unwatchTaskOutput(sessionId: string, agentId: string, taskId: string): Promise<void> {
    const watchKey: string = this.watchKey(sessionId, agentId, taskId);
    if (this.taskWatches.delete(watchKey)) {
      this.notifyTaskListeningChanged();
    }
    if (!this.isConnected()) {
      return;
    }
    await this.sendCommand({
      type: 'task.unwatch',
      requestId: nextWsRequestId(),
      sessionId: sessionId,
      agentId: agentId,
      taskId: taskId
    });
  }

  async stopTask(sessionId: string, agentId: string, taskId: string): Promise<WsResponseFrame> {
    return await this.sendCommand({
      type: 'task.stop',
      requestId: nextWsRequestId(),
      sessionId: sessionId,
      agentId: agentId,
      taskId: taskId
    });
  }

  async backgroundTask(sessionId: string, agentId: string, taskId: string): Promise<WsResponseFrame> {
    return await this.sendCommand({
      type: 'task.background',
      requestId: nextWsRequestId(),
      sessionId: sessionId,
      agentId: agentId,
      taskId: taskId
    });
  }

  private openSocketNow(isReconnect: boolean): void {
    const spec: RcSocketConnectionSpec | undefined = this.spec;
    if (spec === undefined || this.manuallyStopped) {
      return;
    }
    const cookie: string = spec.mode === 'live_relay' ? this.credentials.getRelayCookie(spec.region) : '';
    if (spec.mode === 'live_relay' && (spec.deviceId.trim().length === 0 || cookie.length === 0)) {
      return;
    }
    if (spec.mode === 'live_local' && spec.localBaseUrl.trim().length === 0) {
      return;
    }

    this.clearReconnectTimer();
    this.stopWatchdog();
    this.clearHelloTimer();
    this.teardownSocket(false);
    this.flushDeltaBuffer();
    this.rejectAllPendingCommands('实时连接正在重建。');

    this.generation += 1;
    const gen: number = this.generation;
    this.connecting = true;
    this.connectStartedAt = Date.now();
    this.connected = false;
    this.protocolReady = false;
    this.legacyProtocol = false;
    this.taskWatchUnsupported = false;
    this.notifyHealth(
      isReconnect ? ConnectionHealthState.RECONNECTING : ConnectionHealthState.CONNECTING,
      isReconnect ? '正在重连远端流通道…' : '正在连接远端流通道…'
    );

    const wsUrl: string = RouteBuilder.buildDeviceWsUrl(
      spec.mode,
      spec.region,
      spec.deviceId,
      spec.localBaseUrl,
      spec.hostId
    );
    const headers: Record<string, string> = {};
    if (spec.mode === 'live_relay') {
      headers['Cookie'] = `${RELAY_COOKIE_NAME}=${cookie}`;
    } else if (spec.mode === 'live_local') {
      const token: string = this.credentials.getLocalBearerToken();
      if (token.length > 0) {
        headers['Authorization'] = `Bearer ${token}`;
      }
    }

    const ws: webSocket.WebSocket = webSocket.createWebSocket();
    this.socket = ws;

    ws.on('open', (err: BusinessError) => {
      if (gen !== this.generation || this.manuallyStopped) {
        return;
      }
      if (err !== undefined && err !== null && err.code !== 0) {
        this.handleDisconnect(gen, err.code, err.message ?? '');
        return;
      }
      this.connecting = false;
      this.connected = true;
      this.reconnectAttempt = 0;
      this.lastInboundAt = Date.now();
      this.startWatchdog(gen);
      if (spec.expectLegacyHello === true) {
        this.helloTimer = setTimeout((): void => this.finishNegotiation(gen), LEGACY_HELLO_GRACE_MS);
      } else {
        this.finishNegotiation(gen);
      }
    });

    ws.on('message', (err: BusinessError, value: string | ArrayBuffer) => {
      if (gen !== this.generation || this.manuallyStopped) {
        return;
      }
      if (err !== undefined && err !== null && err.code !== 0) {
        hilog.warn(LOG_DOMAIN, LOG_TAG, 'WS message callback err=%{public}d', err.code);
        return;
      }
      this.lastInboundAt = Date.now();
      const rawText: string = typeof value === 'string' ? value : decodeBinaryMessage(value);
      this.handleRawMessage(gen, rawText);
    });

    ws.on('close', (_err: BusinessError, value: webSocket.CloseResult) => {
      if (gen !== this.generation) {
        return;
      }
      const closeCode: number = value !== undefined ? value.code : 0;
      const closeReason: string = value !== undefined && value.reason !== undefined ? value.reason : '';
      hilog.info(LOG_DOMAIN, LOG_TAG, 'WS closed code=%{public}d', closeCode);
      this.handleDisconnect(gen, closeCode, closeReason);
    });

    ws.on('error', (err: BusinessError) => {
      if (gen !== this.generation) {
        return;
      }
      const code: number = err !== undefined && err !== null ? (err.code ?? -1) : -1;
      const msg: string = err !== undefined && err !== null && err.message !== undefined ? err.message : '';
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'WS error code=%{public}d', code);
      this.handleDisconnect(gen, code, msg);
    });

    const options: webSocket.WebSocketRequestOptions = {
      header: headers
    };
    ws.connect(wsUrl, options).catch((err: BusinessError) => {
      if (gen !== this.generation) {
        return;
      }
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'WS connect rejected code=%{public}d', err.code ?? -1);
      this.handleDisconnect(gen, err.code ?? -1, err.message ?? '');
    });
  }

  private clearHelloTimer(): void {
    if (this.helloTimer >= 0) {
      clearTimeout(this.helloTimer);
      this.helloTimer = -1;
    }
  }

  private finishNegotiation(gen: number): void {
    if (gen !== this.generation || !this.connected || this.protocolReady) {
      return;
    }
    this.clearHelloTimer();
    this.protocolReady = true;
    const wasReconnect: boolean = this.hasEverOpened;
    this.hasEverOpened = true;
    this.notifyHealth(ConnectionHealthState.ONLINE, '');
    void this.resubscribeAll(gen).then((ready: boolean): void => {
      if (!ready || gen !== this.generation || !this.isConnected()) {
        return;
      }
      if (wasReconnect) {
        this.observer?.onSocketReconnected();
      }
      const listeners: WsEventListener[] = this.listeners.slice();
      for (let i: number = 0; i < listeners.length; i++) {
        try {
          listeners[i].onConnectionReady?.(gen, wasReconnect, this.spec?.hostId ?? '');
        } catch (_err) {
          hilog.warn(LOG_DOMAIN, LOG_TAG, 'A WebSocket ready listener failed');
        }
      }
    });
  }

  private handleRawMessage(gen: number, rawText: string): void {
    const envelope: JsonMap | undefined = readWsEnvelope(rawText);
    const type: string = getString(envelope, 'type');
    if (type === 'server.hello') {
      const ws: webSocket.WebSocket | undefined = this.socket;
      if (ws !== undefined && !this.legacyProtocol) {
        this.clearHelloTimer();
        this.legacyProtocol = true;
        this.protocolReady = false;
        this.notifyHealth(ConnectionHealthState.CONNECTING, '正在协商旧版实时协议…');
        this.notifyTaskListeningChanged();
        this.rejectAllPendingCommands('宿主切换到旧版实时协议。');
        const id: string = nextWsRequestId();
        const finish = (): void => this.finishNegotiation(gen);
        this.sendPendingPayload(ws, id, encodeLegacyWsHello(id, this.clientId), LEGACY_HELLO_ACK_MS)
          .then(finish, finish);
      }
      return;
    }
    if (this.legacyProtocol) {
      const resyncs: string[] = decodeLegacyResyncSessions(envelope);
      for (let i: number = 0; i < resyncs.length; i++) {
        void this.resyncLegacySession(gen, resyncs[i]);
      }
    }
    const frame: WsServerFrame | undefined = decodeWsFrame(envelope);
    if (frame === undefined) {
      return;
    }
    if (frame.type === 'ping') {
      this.sendRawFrame({ type: 'pong', nonce: frame.nonce });
      return;
    }
    if (frame.type === 'response') {
      this.resolvePendingCommand(frame);
      this.flushDeltaBuffer();
      this.emitFrame(frame);
      return;
    }
    if (frame.type === 'item.delta') {
      this.enqueueDeltaFrame(frame);
      return;
    }
    this.flushDeltaBuffer();
    if (frame.type === 'task.output') {
      const chunk: WsTaskOutputFrame | undefined = this.acceptTaskOutput(frame);
      if (chunk !== undefined) {
        this.emitFrame(chunk);
      }
    } else {
      if (frame.type === 'task.list') {
        const subscription: SessionSubscription | undefined = this.subscriptions.get(frame.sessionId)?.get(frame.agentId);
        if (subscription !== undefined) {
          subscription.taskSyncGeneration = gen;
        }
      }
      this.emitFrame(frame);
    }
  }

  private discardSessionDeltas(sessionId: string): void {
    for (let i: number = this.deltaOrder.length - 1; i >= 0; i--) {
      const key: string = this.deltaOrder[i];
      if (this.deltaQueue.get(key)?.sessionId === sessionId) {
        this.deltaQueue.delete(key);
        this.deltaOrder.splice(i, 1);
      }
    }
  }

  private async resyncLegacySession(gen: number, sessionId: string): Promise<void> {
    const agents: Map<string, SessionSubscription> | undefined = this.subscriptions.get(sessionId);
    const attemptKey: string = `${gen}:${sessionId}`;
    const attempts: number = this.legacyResyncAttempts.get(attemptKey) ?? 0;
    if (agents === undefined || this.legacyResyncs.get(sessionId) === gen || attempts >= 2) {
      return;
    }
    this.legacyResyncAttempts.set(attemptKey, attempts + 1);
    this.legacyResyncs.set(sessionId, gen);
    this.discardSessionDeltas(sessionId);
    try {
      const snapshots: WsTurnsFrame[] = await this.observer?.onLegacySessionResync?.(sessionId, Array.from(agents.keys())) ?? [];
      const current: Map<string, SessionSubscription> | undefined = this.subscriptions.get(sessionId);
      if (gen !== this.generation || !this.connected || current === undefined) {
        return;
      }
      if (snapshots.length === 0) {
        hilog.warn(LOG_DOMAIN, LOG_TAG, 'Legacy session history could not be refreshed');
      }
      this.discardSessionDeltas(sessionId);
      for (let i: number = 0; i < snapshots.length; i++) {
        if (current.has(snapshots[i].agentId)) {
          this.emitFrame(snapshots[i]);
        }
      }
      if (this.protocolReady) {
        await this.sendCommand({
          type: 'subscribe',
          requestId: nextWsRequestId(),
          sessionId: sessionId,
          agentIds: Array.from(current.keys())
        });
      }
    } catch (_err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'Legacy session resync failed');
    } finally {
      if (this.legacyResyncs.get(sessionId) === gen) {
        this.legacyResyncs.delete(sessionId);
      }
    }
  }

  private enqueueDeltaFrame(frame: WsItemDeltaFrame): void {
    const key: string = `${frame.sessionId}|${frame.agentId}|${frame.turnId}|${frame.itemId}|${frame.field}`;
    const existing: WsItemDeltaFrame | undefined = this.deltaQueue.get(key);
    if (existing !== undefined) {
      existing.delta = `${existing.delta}${frame.delta}`;
      existing.eventCreatedAt = frame.eventCreatedAt;
    } else {
      const copy: WsItemDeltaFrame = {
        type: 'item.delta',
        sessionId: frame.sessionId,
        agentId: frame.agentId,
        eventCreatedAt: frame.eventCreatedAt,
        turnId: frame.turnId,
        itemId: frame.itemId,
        field: frame.field,
        delta: frame.delta
      };
      this.deltaQueue.set(key, copy);
      this.deltaOrder.push(key);
    }
    if (this.batchTimer < 0) {
      this.batchTimer = setTimeout(() => {
        this.batchTimer = -1;
        this.flushDeltaBuffer();
      }, FRAME_BATCH_INTERVAL_MS);
    }
  }

  private flushDeltaBuffer(): void {
    if (this.batchTimer >= 0) {
      clearTimeout(this.batchTimer);
      this.batchTimer = -1;
    }
    if (this.deltaOrder.length === 0) {
      return;
    }
    const keys: string[] = this.deltaOrder.slice();
    this.deltaOrder.length = 0;
    const batch: WsItemDeltaFrame[] = [];
    for (let i: number = 0; i < keys.length; i++) {
      const item: WsItemDeltaFrame | undefined = this.deltaQueue.get(keys[i]);
      if (item !== undefined) {
        batch.push(item);
      }
    }
    this.deltaQueue.clear();
    for (let i: number = 0; i < batch.length; i++) {
      this.emitFrame(batch[i]);
    }
  }

  private emitFrame(frame: WsServerFrame): void {
    const snapshot: WsEventListener[] = this.listeners.slice();
    const hostId: string = this.spec?.hostId ?? '';
    for (let i: number = 0; i < snapshot.length; i++) {
      try {
        snapshot[i].onFrame(frame, hostId);
      } catch (_err) {
        hilog.warn(LOG_DOMAIN, LOG_TAG, 'A WebSocket listener failed');
      }
    }
  }

  private async resubscribeAll(gen: number): Promise<boolean> {
    const sessions: string[] = Array.from(this.subscriptions.keys());
    const watches: Array<[string, TrackedTaskWatch]> = Array.from(this.taskWatches.entries())
      .filter((entry: [string, TrackedTaskWatch]): boolean => entry[1].canReplay);
    let ready: boolean = true;
    for (let i: number = 0; i < sessions.length; i++) {
      if (gen !== this.generation || !this.isConnected()) {
        return false;
      }
      const sid: string = sessions[i];
      const current: Map<string, SessionSubscription> | undefined = this.subscriptions.get(sid);
      if (current === undefined || this.legacyResyncs.get(sid) === gen) {
        continue;
      }
      try {
        await this.sendSubscription(sid, Array.from(current.keys()), gen);
      } catch (_err) {
        ready = false;
      }
    }
    for (let i: number = 0; i < watches.length; i++) {
      if (gen !== this.generation || !this.isConnected()) {
        return false;
      }
      const entry: [string, TrackedTaskWatch] = watches[i];
      const key: string = entry[0];
      const watch: TrackedTaskWatch = entry[1];
      if (this.taskWatches.get(key) === watch) {
        try {
          await this.sendWatch(key, watch, gen);
        } catch (_err) {
        }
      }
    }
    return ready;
  }

  private sendRawFrame(frame: WsClientFrame): void {
    const ws: webSocket.WebSocket | undefined = this.socket;
    if (ws === undefined || !this.connected) {
      return;
    }
    const payload: string = encodeWsClientFrame(frame, this.legacyProtocol);
    ws.send(payload).catch((err: BusinessError) => {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'WS send failed code=%{public}d', err.code ?? -1);
    });
  }

  private async sendCommand(frame: WsClientFrame, acknowledge?: () => void): Promise<WsResponseFrame> {
    if (frame.type === 'pong') {
      this.sendRawFrame(frame);
      const okFrame: WsResponseFrame = {
        type: 'response',
        requestId: '',
        code: RemoteErrorCode.OK
      };
      return okFrame;
    }
    const taskCommand: boolean = frame.type.startsWith('task.');
    if (taskCommand && this.getTaskProtocolSupport() === 'unsupported') {
      throw this.unsupportedTaskCommand(frame.requestId);
    }
    const ws: webSocket.WebSocket | undefined = this.socket;
    if (ws === undefined || !this.isConnected()) {
      throw new RemoteApiError({
        message: '实时通道未连接，稍后将自动重连。',
        bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE,
        recoverable: true
      });
    }
    const requestId: string = frame.requestId;
    const payload: string = encodeWsClientFrame(frame, this.legacyProtocol);
    try {
      return await this.sendPendingPayload(ws, requestId, payload, COMMAND_TIMEOUT_MS, acknowledge);
    } catch (error) {
      if (taskCommand && error instanceof RemoteApiError &&
        (error.bizCode === RemoteErrorCode.CAPABILITY_UNSUPPORTED ||
          (error.bizCode === RemoteErrorCode.VALIDATION_FAILED &&
            /\b(unknown|unsupported|unrecognized)\s+(?:ws\s+)?(?:command|action|message type|frame type)\b/i
              .test(error.message)))) {
        throw this.unsupportedTaskCommand(requestId, error.message);
      }
      throw error as Error;
    }
  }

  private unsupportedTaskCommand(requestId: string, message: string = '当前宿主的实时协议未提供此任务指令。'): RemoteApiError {
    return new RemoteApiError({
      message: message,
      bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED,
      requestId: requestId,
      recoverable: false
    });
  }

  private sendPendingPayload(ws: webSocket.WebSocket, requestId: string, payload: string,
    timeoutMs: number, acknowledge?: () => void): Promise<WsResponseFrame> {
    return new Promise<WsResponseFrame>((resolve, reject) => {
      const rejectTyped = (err: RemoteApiError): void => {
        reject(err);
      };
      const timerId: number = setTimeout(() => {
        this.pendingCommands.delete(requestId);
        rejectTyped(new RemoteApiError({
          message: '实时指令响应超时。',
          bizCode: RemoteErrorCode.WS_PROTOCOL_ERROR,
          requestId: requestId,
          recoverable: true
        }));
      }, timeoutMs);
      this.pendingCommands.set(requestId, {
        acknowledge: acknowledge,
        resolve: resolve,
        reject: rejectTyped,
        timerId: timerId
      });
      ws.send(payload).catch((err: BusinessError) => {
        const entry: PendingCommand | undefined = this.pendingCommands.get(requestId);
        if (entry !== undefined) {
          clearTimeout(entry.timerId);
          this.pendingCommands.delete(requestId);
        }
        rejectTyped(new RemoteApiError({
          message: err.message ?? 'WebSocket 发送失败',
          bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE,
          requestId: requestId,
          recoverable: true
        }));
      });
    });
  }

  private resolvePendingCommand(frame: WsResponseFrame): void {
    const pending: PendingCommand | undefined = this.pendingCommands.get(frame.requestId);
    if (pending === undefined) {
      return;
    }
    clearTimeout(pending.timerId);
    this.pendingCommands.delete(frame.requestId);
    if (frame.code === RemoteErrorCode.OK) {
      pending.acknowledge?.();
      pending.resolve(frame);
      return;
    }
    pending.reject(new RemoteApiError({
      message: frame.msg ?? `WS Error ${frame.code}`,
      bizCode: frame.code,
      requestId: frame.requestId,
      recoverable: frame.code !== RemoteErrorCode.UNAUTHORIZED
    }));
  }

  private rejectAllPendingCommands(reason: string): void {
    const entries: Array<[string, PendingCommand]> = Array.from(this.pendingCommands.entries());
    this.pendingCommands.clear();
    for (let i: number = 0; i < entries.length; i++) {
      const pending: PendingCommand = entries[i][1];
      clearTimeout(pending.timerId);
      pending.reject(new RemoteApiError({
        message: reason,
        bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE,
        recoverable: true
      }));
    }
  }

  private startWatchdog(gen: number): void {
    this.stopWatchdog();
    this.watchdogTimer = setInterval(() => {
      if (gen !== this.generation || !this.connected || this.manuallyStopped) {
        this.stopWatchdog();
        return;
      }
      const elapsed: number = Date.now() - this.lastInboundAt;
      if (elapsed >= DEAD_LINK_TIMEOUT_MS) {
        hilog.warn(LOG_DOMAIN, LOG_TAG, 'WS heartbeat timeout after %{public}dms; reconnecting', elapsed);
        this.handleDisconnect(gen, 4000, 'heartbeat_timeout');
      }
    }, WATCHDOG_INTERVAL_MS);
  }

  private stopWatchdog(): void {
    if (this.watchdogTimer >= 0) {
      clearInterval(this.watchdogTimer);
      this.watchdogTimer = -1;
    }
  }

  private handleDisconnect(gen: number, code: number, detail: string): void {
    if (gen !== this.generation) {
      return;
    }
    this.generation += 1;
    this.connected = false;
    this.connecting = false;
    this.stopWatchdog();
    this.clearHelloTimer();
    this.protocolReady = false;
    this.flushDeltaBuffer();
    this.teardownSocket(false);
    this.rejectAllPendingCommands('连接已断开');

    if (this.manuallyStopped) {
      return;
    }

    const responseStatus: RegExpMatchArray | null = detail.match(/\bhttp(?:\s+|[:/])([45]\d{2})\b/i);
    const gatewayStatus: RegExpMatchArray | null = detail.match(/\b(502|503|504)\b/);
    const status: number = responseStatus !== null ? Number(responseStatus[1]) :
      (gatewayStatus !== null ? Number(gatewayStatus[1]) : code);
    if (status === 401 || status === 403 || status === 404) {
      this.notifyHealth(ConnectionHealthState.DISCONNECTED, `目标拒绝实时连接 (HTTP ${status})`);
      this.observer?.onSocketHandshakeRejected?.(status);
      if ((this.spec?.hostId ?? '').length > 0) {
        this.scheduleReconnect();
      }
      return;
    }
    if (status === 502 || status === 503 || status === 504) {
      this.notifyHealth(ConnectionHealthState.HOST_SLEEPING, `目标休眠或暂不可达 (HTTP ${status})`);
      this.scheduleReconnect();
      return;
    }
    if (code === 1008) {
      hilog.error(LOG_DOMAIN, LOG_TAG, 'WS closed with policy violation 1008');
    }
    this.notifyHealth(ConnectionHealthState.RECONNECTING, '实时连接中断，正在自动重连…');
    this.scheduleReconnect();
  }

  private scheduleReconnect(): void {
    this.clearReconnectTimer();
    if (this.manuallyStopped || this.spec === undefined) {
      return;
    }
    const idx: number = Math.min(this.reconnectAttempt, BACKOFF_SCHEDULE_MS.length - 1);
    const baseDelay: number = BACKOFF_SCHEDULE_MS[idx];
    const jitter: number = Math.floor(Math.random() * 600);
    this.reconnectAttempt += 1;
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = -1;
      this.openSocketNow(true);
    }, baseDelay + jitter);
  }

  private clearReconnectTimer(): void {
    if (this.reconnectTimer >= 0) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = -1;
    }
  }

  private teardownSocket(graceful: boolean): void {
    const ws: webSocket.WebSocket | undefined = this.socket;
    this.socket = undefined;
    if (ws === undefined) {
      return;
    }
    try {
      ws.off('open');
      ws.off('message');
      ws.off('close');
      ws.off('error');
      if (graceful) {
        void ws.close({ code: 1000, reason: 'client_disconnect' }).catch(() => {
        });
      } else {
        void ws.close().catch(() => {
        });
      }
    } catch (_err) {
    }
  }

  private notifyTaskListeningChanged(): void {
    try {
      this.observer?.onTaskListeningChanged?.();
    } catch (_err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'A task listening state observer failed');
    }
  }

  private notifyHealth(state: ConnectionHealthState, reason?: string): void {
    if (this.observer !== undefined) {
      this.observer.onSocketHealthChanged(state, reason);
    }
  }
}
