export type RelayRegion = 'mainland-cn' | 'global';

export type RouteLayer = 'relay' | 'device_proxy' | 'ssh_host_proxy';

export type ProtocolTier = 'v2_7' | 'legacy_2_4' | 'unknown';

export type PermissionMode = 'manual' | 'yolo' | 'auto';

export type TurnOutcome = 'completed' | 'interrupted' | 'failed';

export type GitFileStatus =
  | 'clean'
  | 'modified'
  | 'added'
  | 'deleted'
  | 'renamed'
  | 'untracked'
  | 'ignored'
  | 'conflicted';

export type GoalControlAction = 'pause' | 'resume' | 'cancel' | 'edit';

export enum ConnectionHealthState {
  DISCONNECTED = 'disconnected',
  CONNECTING = 'connecting',
  ONLINE = 'online',
  HOST_SLEEPING = 'host_sleeping',
  AUTH_EXPIRED = 'auth_expired',
  RECONNECTING = 'reconnecting',
  RATE_LIMITED = 'rate_limited'
}

export enum RemoteErrorCode {
  OK = 0,
  NETWORK_UNAVAILABLE = -1,
  WS_PROTOCOL_ERROR = -2,
  ORIGINAL_FILE_UNAVAILABLE = -6,
  TARGET_SELECTION_SUPERSEDED = -5,
  INVALID_RESPONSE = -4,
  CAPABILITY_UNSUPPORTED = -3,
  HTTP_UNAUTHORIZED = 401,
  HTTP_RATE_LIMITED = 429,
  HTTP_BAD_GATEWAY = 502,
  HTTP_SERVICE_UNAVAILABLE = 503,
  HTTP_GATEWAY_TIMEOUT = 504,
  VALIDATION_FAILED = 40001,
  PROVIDER_OAUTH_MANAGED = 40003,
  DUPLICATE_WORKSPACE_DIR = 40006,
  UNAUTHORIZED = 40101,
  NO_PROVIDER_CONFIGURED = 40110,
  PROVIDER_NO_CREDENTIAL = 40111,
  PROVIDER_CREDENTIAL_REJECTED = 40112,
  MODEL_NOT_RESOLVED = 40113,
  SESSION_NOT_FOUND = 40401,
  PROMPT_NOT_FOUND = 40402,
  INTERACTION_NOT_FOUND = 40404,
  TASK_NOT_FOUND = 40406,
  FILE_ID_NOT_FOUND = 40407,
  MCP_SERVER_NOT_FOUND = 40408,
  PATH_NOT_FOUND = 40409,
  WORKSPACE_NOT_FOUND = 40410,
  PROVIDER_NOT_FOUND = 40412,
  MODEL_NOT_FOUND = 40413,
  SKILL_NOT_FOUND = 40415,
  CAPABILITY_NOT_FOUND = 40418,
  PLUGIN_NOT_FOUND = 40419,
  HOST_NOT_FOUND = 40420,
  TURN_NOT_FOUND = 40421,
  SESSION_BUSY = 40901,
  INTERACTION_ENDED = 40902,
  PROMPT_ALREADY_COMPLETED = 40903,
  PATH_IS_DIRECTORY = 40906,
  BINARY_FILE_UTF8_REJECTED = 40907,
  GIT_UNAVAILABLE = 40908,
  COMPACT_UNAVAILABLE = 40910,
  UNDO_NOT_ALLOWED = 40911,
  SKILL_NOT_USER_ACTIVATABLE = 40912,
  PATH_ALREADY_EXISTS = 40919,
  PAGE_TOKEN_MISMATCH = 40922,
  TITLE_GEN_UNAVAILABLE = 40923,
  HOST_NOT_READY = 40926,
  PROMPT_ID_CONFLICT = 40927,
  MCP_OAUTH_FAILED = 40929,
  ENVIRONMENT_UNAVAILABLE = 40930,
  SESSION_OCCUPIED = 40931,
  SESSION_UPDATED_EXTERNALLY = 40932,
  TASK_NOT_BACKGROUNDABLE = 40933,
  TOWER_CANNOT_ENTER = 40935,
  AGENT_CANNOT_CLOSE = 40939,
  FILE_TOO_LARGE = 41302,
  PATH_ESCAPES_WORKSPACE = 41304,
  SEARCH_TIMEOUT = 41305,
  AUTH_BAN = 42901,
  TOO_MANY_FS_WATCHES = 42902,
  INTERNAL_ERROR = 50001,
  PERSISTENCE_ERROR = 50003,
  CATALOG_UNAVAILABLE = 50004
}

export interface ValidationFieldError {
  path: string;
  message: string;
}

export interface ServerEnvelope<T> {
  code: number;
  msg: string;
  data: T | null;
  requestId: string;
  details?: ValidationFieldError[];
  detailsRawJson?: string;
}

export interface RemoteTargetContext {
  deviceId: string;
  hostId?: string;
  routeLayer: RouteLayer;
  region: RelayRegion;
}

export interface RemoteApiErrorOptions {
  message: string;
  httpStatus?: number;
  bizCode?: number;
  requestId?: string;
  recoverable?: boolean;
  retryAfterMs?: number;
  details?: ValidationFieldError[];
  rawDataJson?: string;
}

export class RemoteApiError extends Error {
  httpStatus: number = 0;
  bizCode: number = RemoteErrorCode.NETWORK_UNAVAILABLE;
  requestId: string = '';
  recoverable: boolean = true;
  retryAfterMs: number = 0;
  details: ValidationFieldError[] = [];
  rawDataJson: string = '';

  constructor(options: RemoteApiErrorOptions) {
    super(options.message);
    this.name = 'RemoteApiError';
    this.httpStatus = options.httpStatus ?? 0;
    this.bizCode = options.bizCode ?? RemoteErrorCode.NETWORK_UNAVAILABLE;
    this.requestId = options.requestId ?? '';
    this.recoverable = options.recoverable ?? true;
    this.retryAfterMs = options.retryAfterMs ?? 0;
    this.details = options.details ?? [];
    this.rawDataJson = options.rawDataJson ?? '';
  }

  isAuthExpired(): boolean {
    return this.httpStatus === RemoteErrorCode.HTTP_UNAUTHORIZED ||
      this.bizCode === RemoteErrorCode.UNAUTHORIZED;
  }

  isHostSleeping(): boolean {
    return this.httpStatus === RemoteErrorCode.HTTP_GATEWAY_TIMEOUT ||
      this.httpStatus === RemoteErrorCode.HTTP_BAD_GATEWAY ||
      this.httpStatus === RemoteErrorCode.HTTP_SERVICE_UNAVAILABLE;
  }

  isRateLimited(): boolean {
    return this.httpStatus === RemoteErrorCode.HTTP_RATE_LIMITED ||
      this.bizCode === RemoteErrorCode.AUTH_BAN ||
      this.bizCode === RemoteErrorCode.TOO_MANY_FS_WATCHES;
  }

  isSessionOccupied(): boolean {
    return this.bizCode === RemoteErrorCode.SESSION_OCCUPIED;
  }

  isCapabilityUnsupported(): boolean {
    return this.bizCode === RemoteErrorCode.CAPABILITY_UNSUPPORTED;
  }
}
