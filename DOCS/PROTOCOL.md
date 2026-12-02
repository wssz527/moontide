# Kimi Code 鸿蒙原生远程控制端协议规范（`DOCS/PROTOCOL.md`）

> **当前桌面端对照基线**为 Kimi Code Desktop `1.5.1`。客户端保留 Server `2.7.2` 协议主栈及 Server `2.8.x` 扩展（`kimi_agent_protocol_version: "1.0.0"`）。公网中转规则沿用 `code-rc.kimi.com`（海外区 `code-rc.kimi.ai`）实测抓包。
> **参考样本**包括 Desktop `1.4.2`（Server `2.7.2`）的 [OpenAPI](samples/desktop-openapi.json)（101 路径 / 131 操作）和 [AsyncAPI](samples/desktop-asyncapi.json)（28 种 WS 帧），以及[公网抓包摘要](samples/code-rc-live-capture-summary.md)、[官方 Server API 参考](samples/server-api-official.md)和 CLI `2.4.1` 的 [OpenAPI](samples/openapi.json) 与 [AsyncAPI](samples/asyncapi.json)。
> 客户端通过 `GET /api/v1/meta` 按宿主判断能力，兼容旧 WS 握手、常见入站信封与部分 REST 路由。核对宿主的实际协议时查看该宿主的 `/openapi.json` 与 `/asyncapi.json`。

---

## 1. 三层网络路由架构

客户端请求按目标资源严格划分三层路由，由 Phase 2/4 的 `RouteBuilder` 与 `RcpClient` 统一拼接：

| 层级 | 路由前缀 | 宿主对象 | 鉴权方式 | 响应格式 |
| :--- | :--- | :--- | :--- | :--- |
| **第 1 层：中转平台层（Relay）** | 国内：`https://code-rc.kimi.com`<br>海外：`https://code-rc.kimi.ai` | 公网云中转平台（账号、设备注册表） | `Cookie: code-rc-session=<...>` | **裸 JSON** 或 `204 No Content`（**无** `{ code, msg, data }` 信封） |
| **第 2 层：单机透传层（Device Proxy）** | REST：`https://code-rc.kimi.com/devices/{deviceId}/api/v1/...`<br>WS：`wss://code-rc.kimi.com/devices/{deviceId}/api/v1/ws`<br>本地直连开发态：`http(s)://<host>:<port>/api/v1/...` | 单台在线宿主机 Kimi Code 实例 | 公网模式：HTTP 与 WS Upgrade 均纯靠 `Cookie: code-rc-session`（**不传 WS subprotocol**）<br>本地直连：`Authorization: Bearer <token>` / WS `Sec-WebSocket-Protocol: kimi-code.bearer.<token>` | 统一信封 `{ code, msg, data, request_id, details? }`；二进制流端点除外 |
| **第 3 层：SSH 主机代理层（SSH Host Proxy）** | REST：`https://code-rc.kimi.com/devices/{deviceId}/api/v1/hosts/{hostId}/proxy/api/v1/...`<br>WS：`wss://code-rc.kimi.com/devices/{deviceId}/api/v1/hosts/{hostId}/proxy/api/v1/ws` | 经由受控电脑 SSH 隧道反代的远端开发机 | 继承第 2 层鉴权 | 复用第 2 层信封、错误码、二进制流与实时帧语义 |

### 1.1 路由选择与 `hostId` 透传规则

- 拉取工作区与会话总览时，在单机透传层传 `hosts=include`（如 `GET /api/v1/workspaces?hosts=include`、`GET /api/v1/sessions?view=by_workspace&hosts=include`），返回的远端工作区/会话对象携带 `host_id` 字段，失联主机列表归集于 `unavailable_hosts`。
- 当用户进入带有 `host_id` 的会话或切换至指定 SSH 主机时，REST 请求前缀切换为 `/devices/{deviceId}/api/v1/hosts/{hostId}/proxy/api/v1/...`。同一电脑内，`WorkspaceFocusStore.selectSession(..., hostId)` 会更新隐式 REST 目标。调用时传 `hostId` 可覆盖，传空字符串明确请求宿主机。切换电脑或显式切换 SSH 主机使用 `IRemoteDataSource.selectTarget(deviceId, hostId?)`。

---

## 2. 认证、Cookie 规则与 WebSocket 握手

### 2.1 公网 `code-rc-session` Cookie 规范（实测确证）

| 属性 | 实测值 | Phase 4 鸿蒙端实现约束 |
| :--- | :--- | :--- |
| Cookie 名称 | `code-rc-session` | 唯一核心公网远程控制凭证（`bnc-uuid` / `sensorsdata2015jssdkcross` 仅为访客/埋点 Cookie，不参与鉴权） |
| Domain | `code-rc.kimi.com`（精确主机，海外区 `code-rc.kimi.ai`） | 按区域严格绑定，不得跨区复用 |
| Path | `/` | 覆盖中转层、单机透传层及 SSH 代理层 |
| HttpOnly | **`true`** | **关键红线**：网页前端 `document.cookie` 不可读取。普通（非隐身）`ArkWeb` 登录桥接页必须调用原生 `webview.WebCookieManager.fetchCookieSync('https://code-rc.kimi.com', false)` 提取 HttpOnly Cookie，交给 `AuthVault` 后立即销毁 WebView。第二参数必须与当前 WebView 的隐身状态一致 |
| Secure / SameSite | `true` / `Lax` | 仅限 HTTPS / WSS 传输 |

### 2.2 OAuth 换票入口

- 若客户端持有 Kimi OAuth Token，可通过中转层 `POST /auth/exchange` 提交 `{ access_token, refresh_token, expires_in }`，平台返回 `204 No Content` 并在响应头 `Set-Cookie` 下发 `code-rc-session`。
- 标准交互登录仍以 `ArkWeb` 承载官方登录页完成认证后提取 `code-rc-session` 为主路径；`POST /auth/exchange` 在 `IRemoteDataSource` 中同步保留显式契约入口 `exchangeRelayOAuthToken`。

### 2.3 本机凭证存储与账号范围

`AuthVault` 分区域保存账号槽位、当前账号与各账号上次连接的真实电脑。优先写入 AssetStoreKit。资产库无法写入时，使用 HUKS 托管的 AES-GCM 密钥加密快照。Preferences 只接收密文和存储来源标记。两个安全后端均不可写时，当前进程可继续使用凭证，`getSummary().hasUnpersistedCredentials` 会反映这一状态。`clearRelayCookie(region)` 只移除该区域的当前账号，其余槽位可再手动选择。

### 2.4 每主机 WebSocket、握手与心跳

1. **公网模式握手**使用 §1 中目标主机的 WS URL。Upgrade 请求头携带 `Cookie: code-rc-session=<...>`，**严禁传递任何 `Sec-WebSocket-Protocol` subprotocol**。
2. **本地直连模式（`kimi web`）**：客户端使用 `Authorization: Bearer <token>` 鉴权。
3. **当前握手**：`2.7.2` 连接打开后即可收发平铺帧。客户端收到旧版 `server_hello` 时，使用 `client_hello`、`subscribe_v2` 和 `unsubscribe_v2`，将 `ack.id` 映射为请求 ID。旧版 `ping` 带 `payload.nonce` 时，`pong` 回传该值。对旧版或版本不明的宿主，等待 `server_hello` 的时间上限为 500ms。
4. **当前协议的 `request_id` 约束**：除 `pong` 外，所有平铺上行命令必须携带非空字符串 `request_id`。缺失或不可解析时服务端以关闭码 **`1008`** 断开。
5. **双向心跳与死链判定**：
   - 服务端每 **`10s`** 发送 `{ "type": "ping" }`。
   - 客户端收到后立即回复 `{ "type": "pong" }`（无 `nonce` 字段）。
   - 服务端连续 **`20s`** 未收到任何入帧会主动断开连接。
   - 客户端连续 **`25s`** 未收到任何下行帧须主动判定死链并进入重连状态。

当前设备的主宿主机和每台已启用且就绪的 SSH 主机各用一个 `RcSocketEngine`，独立维持心跳、重连退避和订阅恢复。会话订阅、任务监听和控制走会话归属的主机通道。审批等已绑定会话的交互写请求也按实际宿主路由，界面在对应 `(deviceId, hostId)` 通道未就绪时禁用相关写操作。SSH 通道故障只更新该主机的就绪度，全局连接健康由主宿主机维护。

`WsEventListener.onFrame(frame, sourceHostId)` 与 `onConnectionReady(generation, reconnected, sourceHostId)` 的 `sourceHostId` 是客户端取自当前连接的来源参数，主宿主机为 `''`，SSH 为该主机 ID。它是连接元数据。消费端按来源校验会话和任务归属，防止不同主机使用相同 `session_id` 或 `task_id` 时串写。已切换目标或已被替换的连接回调会被丢弃。

旧版宿主可通过 `resync_required` 帧或 `ack.payload.resync_required` 指示需要重建一个已订阅的会话。客户端拉取该会话的历史快照并重新订阅。现代 `/agents/{agent_id}/turns` 路由缺失时，改读 2.4.1 样本中的 `/transcript?agent_id=…`，恢复可识别的回合、消息、思考和工具记录。恢复使用最新历史页并保留 `has_more`，重新订阅时沿用现有订阅格式。旧事件和 transcript 操作日志的游标回放仍需宿主样本验证。

---

## 3. 统一信封、错误码分段与连接状态机

### 3.1 单机透传层统一信封

除明确标注为二进制流的接口与中转平台层接口外，单机 REST 响应 HTTP 状态通常为 `200`（创建供应商为 `201`，删除供应商为 `204` 无 Body），业务结果位于信封 `code` 字段：

```json
{
  "code": 0,
  "msg": "success",
  "data": {},
  "request_id": "01JZX4A6E7M8V0R3Q0N2K2M5Q9",
  "details": []
}
```

- `code === 0` 表示业务成功。调用方可附带 `X-Request-Id` 请求头，不合规值由服务端重写为 ULID。
- 列表支持裸数组、`items`、`entries` 和相应的业务键名。模型、供应商及供应商目录样本使用 `items`，插件市场使用 `entries`，复制供应商动作使用 `providers`。字段读取兼容 snake_case 和 camelCase。
- **重要细节**：部分非 0 错误仍携带有效 `data`（例如 `:undo` 返回 `40911` 时携带拒绝原因及可撤销计数，`:abort` 返回 `40903` 时携带 `{ aborted: false }`），解析层须先判 `code`，同时保留 `data` 供上层读取。

### 3.2 HTTP 网关异常与连接健康态转换表

| 触发条件 | 目标 `ConnectionHealthState` | 客户端处理约定 |
| :--- | :--- | :--- |
| 初始未连接或账号已登录但尚未选设备 | `DISCONNECTED` | 根据 `remoteAccessState` 展示登录或设备选择入口 |
| 发起首次握手 / 切换目标设备 | `CONNECTING` | 展示连接中轻量指示器 |
| `GET /api/v1/meta` 正常且 WS 活跃 | `ONLINE` | 正常收发消息、审批与工作区操作 |
| 设备透传返回 HTTP **`504`** / **`502`** / **`503`** | **`HOST_SLEEPING`** | 显示电脑休眠或离线状态，保留同一目标的缓存。后台按指数退避探活 `GET /api/v1/healthz` |
| 中转账号请求确认 HTTP **`401`**，或用户主动退出 | **`AUTH_EXPIRED`** | 停止重连，清除对应账号槽位的凭证，用户可从界面主动打开登录入口 |
| 设备或 SSH 返回 HTTP **`401`** / **`403`** / **`404`**，或单机业务码 `40101` / `404xx` | 目标请求失败 | 保留中转凭证。连接目标时遇到 HTTP 401，可通过 `/auth/me` 单独确认中转账号状态 |
| 返回 HTTP **`429`**（信封 `42901` 鉴权失败 10 次/60s 封禁 60s，或 `42902` fs watch 超限） | **`RATE_LIMITED`** | 按退避窗口提示限流并暂停高频轮询 |
| WS 心跳超时（25s）、非正常断开或网络抖动 | **`RECONNECTING`** | 自动指数退避重建 WS；重连成功后重新发送 `subscribe`，以服务端下发的最新 `turns` / `agent` / `context` / `goal` / `todo` / `task.list` / `interaction` 覆盖本地状态，再触发一次待处理交互校验 |

### 3.3 单机业务错误码分段总表

| 码段 | 语义 | 关键错误码与客户端行为 |
| :--- | :--- | :--- |
| `0` | 成功 | 正常处理 `data` |
| `400xx` | 请求校验失败 | `40001` 参数校验错误（`details` 列出 `{ path, message }`）；`40003` OAuth 托管供应商禁止手动编辑删除；`40006` 工作区目录重复 |
| `401xx` | 鉴权与模型就绪度 | `40101` 未授权；`40110` 尚未配置供应商；`40111` 供应商无凭证；`40112` 供应商凭证被拒；`40113` 模型别名未解析 |
| `404xx` | 资源不存在 | `40401` 会话；`40402` Prompt；`40404` 交互；`40406` 任务；`40407` 上传文件；`40408` MCP 服务；`40409` 文件路径；`40410` 工作区；`40412` 供应商；`40413` 模型；`40415` Skill；`40418` 能力项；`40419` 插件；`40420` SSH 主机；`40421` Turn |
| `409xx` | 状态冲突 | `40901` 会话/Agent 正忙；`40902` 审批/提问已结束；`40903` Prompt 已完成；`40906` 目标为目录；`40907` 二进制文件不支持强制 UTF-8；`40908` 非 Git 仓库或无 git 命令；`40910` 无法执行压缩；`40911` 无法撤销（跨压缩边界或非用户输入起始）；`40912` Skill 不可由用户触发；`40919` 目录已存在；`40922` `page_token` 与查询条件不匹配；`40923` 标题生成不可用；`40926` SSH 主机未就绪；`40927` `prompt_id` 幂等键冲突；`40929` MCP OAuth 失败；`40930` 运行环境不可用；**`40931` 会话被其他客户端占用写锁**（提示等待或经用户确认后调用 `:takeover`）；**`40932` `:undo` 时检测到他端更新**（服务端已刷新历史，提示用户复核后重试）；**`40933` 任务不可转后台**（如 AgentSwarm 成员）；`40935` 无法进入 Tower 模式 |
| `413xx` | 体积与边界超限 | `41302` 文件读取超过 10 MiB 上限；`41304` 路径越界逃逸工作区；`41305` grep 搜索超时 |
| `429xx` | 频控 | `42901` 鉴权失败封禁；`42902` 文件监听数超限 |
| `500xx` | 服务端内部错误 | `50001` 未捕获异常；`50003` 持久化/输出读写失败；`50004` models.dev 目录不可用 |
| `6xxxx` / `7xxxx` / `8xxxx` | 透传错误 | 工具运行时 / LLM 上游供应商 / MCP 服务透传错误，`msg` 携带上游原文 |

---

## 4. 版本探测（`GET /api/v1/meta`）与 `2.7.2` vs `2.4.1` 差异对照

### 4.1 `GET /api/v1/meta` 探测响应（Desktop `2.7.2` 实测）

```json
{
  "kimi_agent_protocol_version": "1.0.0",
  "server_version": "2.7.2",
  "product": "kimi-code-desktop",
  "capabilities": {
    "websocket": true,
    "file_upload": true,
    "fs_query": true,
    "mcp": true,
    "tasks": true,
    "interactions_list": true,
    "session_wait": true
  },
  "server_id": "01M83C7NQFJ9VBHN85CN5A1HE1",
  "started_at": "2026-11-23T04:57:07.679Z",
  "open_in_apps": [],
  "dangerous_bypass_auth": false,
  "experimental_flags": {
    "notify_user": true,
    "wait_for": true,
    "prompt_prediction": false,
    "subagent_fork": false,
    "tower": true,
    "tool-select": true
  },
  "features": [
    { "name": "skill", "state": "Active", "meta": {} },
    { "name": "btw", "state": "Active", "meta": {} }
  ]
}
```

- `server_version` 与 `kimi_agent_protocol_version` 共同决定 `protocolTier`。`capabilities` 描述 WS 和其他宿主能力，`experimental_flags.tower` 控制 Tower 模式。版本信息缺失时读取运行时 `/asyncapi.json` 作为握手提示。收到 `server_hello` 时启用旧版握手。
- 会话列表、批量归档或恢复、MCP 管理默认请求 `/api/v1`。对应操作返回通用 HTTP 404 且 `meta` 提供版本信息时，读取 `/openapi.json`。Schema 仅声明该方法的 `/api/v2` 路由时，按目标与方法缓存回退结果。会话列表适配旧版查询字段和嵌套摘要。
- 入站 WS 解包 `payload`，兼容 snake_case 和 camelCase 字段以及点号和下划线帧名。历史回放、旧版原始事件流和任务指令的完整兼容性仍需在旧宿主验收。

### 4.2 Desktop `2.7.2` 主基线与 CLI `2.4.1` 核心协议差异表

| 维度 | Desktop `2.7.2`（主基线） | CLI `2.4.1`（历史对照） |
| :--- | :--- | :--- |
| **REST 规模** | 101 条规范路径 / 131 个操作 + 动态冒号分发器 | 106 条路径 / 127 个操作 |
| **会话列表与批量操作** | 统一收拢在 `GET /api/v1/sessions`（支持 `view=by_workspace`、`group_page_size`、`hosts=include`、`include=git`、`page_token`）与 `POST /api/v1/sessions:archive` / `:restore` | 分散在 `/api/v1/sessions` 与 `/api/v2/sessions*` |
| **对话历史分页** | `GET /api/v1/sessions/{id}/agents/{agent_id}/turns`（按 `before_ordinal` 分页，单页 ≤ 1 MiB） | `/messages`、`/messages/{id}`、`/transcript*` |
| **会话实时控制** | 新增 `POST /sessions/{id}/steer`、`:cancel`、`:wait`、`GET /sessions/{id}/interactions`、`/environment`、`/environments` | 旧版依赖 `/runtime`、`/snapshot`、`/status`、`/tasks`、`/children`、`/goal` |
| **SSH 远程主机与代理** | 全套 `/api/v1/hosts*` 与 `/api/v1/hosts/{id}/proxy/{*}` | 无 |
| **MCP 管理面** | 统一收拢在 `/api/v1/mcp/*`（`GET /api/v1/mcp/servers` 直接返回管理数组，含 `inspect` / `test` / `auth:*`） | 分裂在 `/api/v1/mcp/servers`（`{ servers }`）与 `/api/v2/mcp/*` |
| **跨代模型切换确认规则** | 实测 `GET /api/v1/client-configs/model_switch_confirm`（连字符 + GET） | `POST /api/v1/client_configs`（下划线 + POST） |
| **已移除旧接口** | 移除 `/api/v1/gui/store/*`、`/api/v1/connections`、`/api/v2/*`、`/workspaces/{id}/add-dir`（由 `PATCH /workspaces/{id}` + `POST /workspaces/{id}/primary` 替代） | 仍存在 |
| **WebSocket 协议** | **28 种帧**（7 上行 + 21 下行）；无 `server_hello`/`ack`/`subscribe_v2`/`resync_required`；统一 `request_id` + `response`；全局事件扁平化（`session`/`workspace`/`config`/`invalidated`/`event.capability.changed`/`event.host.changed`）；上下文用量帧为 `context` | **19 种帧**；`server_hello` + `ack` + `subscribe_v2` + `resync_required` + `abort` + `ping(nonce)`；全局事件带 `payload` 包裹；用量帧为 `usage` |

---

## 5. 第 1 层：中转平台级 REST 契约（裸 JSON）

全部请求头携带 `Cookie: code-rc-session=<...>`（无单机信封）：

| 方法 | 路径 | 请求体 | 响应 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `GET` | `/auth/me` | — | `200`: `{ user_id, nickname, avatar, level, user_level_name }` | 校验当前公网登录态 |
| `POST` | `/auth/exchange` | `{ access_token, refresh_token, expires_in }` | `204` + `Set-Cookie: code-rc-session` | 使用 OAuth Token 换取中转会话 Cookie |
| `POST` | `/auth/logout` | — | `2xx` | 注销中转会话并清除 Cookie |
| `GET` | `/v1/remote/devices` | — | `200`: `{ devices: RcDevice[], max_devices: number }` | 获取账号绑定的远程电脑列表（实测默认 `max_devices: 3`） |
| `PATCH` | `/v1/remote/devices/{deviceId}` | `{ alias: string }` | `2xx` | 重命名远程电脑 |
| `POST` | `/v1/remote/devices/{deviceId}/deactivate` | — | `2xx` | 远程将设备下线（需在本机重新开启恢复） |
| `DELETE` | `/v1/remote/devices/{deviceId}` | — | `2xx` | 从设备注册表移除记录 |

`RcDevice` 实测字段：`device_id`, `alias`, `client_version`, `platform` (`darwin` / `win32` / `linux`), `status` (`online` / `offline` 等), `local_base_url`, `created_at`, `updated_at`, `last_remote_access_at`。

---

## 6. 第 2/3 层：单机透传与 SSH 代理全量 REST 契约（Desktop `2.7.2`）

以下路径均挂载于单机透传层 `/devices/{deviceId}` 或 SSH 代理层 `/devices/{deviceId}/api/v1/hosts/{hostId}/proxy` 之下。

### 6.1 服务元信息与健康检查（`meta`）

| 方法 | 路径 | 关键入参 / 请求体 | 响应 `data` | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/healthz` | — | `{ ok: true }` | 存活探针（本地免鉴权；公网经中转网关仍需 Cookie） |
| `GET` | `/api/v1/meta` | — | `ServerMeta` | 版本、协议号、能力表、实验开关与特性状态 |
| `GET` | `/api/v1/kap.md` | — | `text/markdown` | 服务端内置 KAP 协议 Markdown 规范 |
| `POST` | `/api/v1/shutdown` | `query: if_idle?` | `{ ok: boolean }` | 优雅关闭服务（默认仅 loopback 挂载） |
| `GET` | `/openapi.json` / `/asyncapi.json` | — | OpenAPI / AsyncAPI JSON | 实时自描述规范 |

### 6.2 认证、账户用量与远程控制隧道（`auth` & `remote-control`）

| 方法 | 路径 | 关键入参 / 请求体 | 响应 `data` | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/auth` | — | `{ models_ready, providers_count, managed_provider }` | 宿主机模型就绪度与托管登录状态 |
| `POST` | `/api/v1/oauth/login` | `{ provider?, region? }` | `{ flow_id, provider, status, verification_uri?, verification_uri_complete?, user_code?, expires_in?, interval?, expires_at? }` | 发起设备码 OAuth 登录 |
| `GET` | `/api/v1/oauth/login` | `query: provider?` | `OAuthLoginFlow \| null` | 轮询设备码登录状态 |
| `DELETE` | `/api/v1/oauth/login` | `query: provider?` | `{ cancelled, status }` | 取消待处理登录流 |
| `POST` | `/api/v1/oauth/logout` | `{ provider? }` | `{ logged_out: true, provider }` | 注销托管 OAuth（默认 `managed:kimi-code` 同时关闭远程隧道） |
| `GET` | `/api/v1/oauth/region` | — | `{ region: "mainland-cn" \| "global" }` | 宿主机所属区域 |
| `GET` | `/api/v1/oauth/usage` | `query: provider?` | `{ kind: "ok", quota: { usages, extraUsage } }` 或 `{ kind: "error", message, status? }` | 套餐额度（`limit5h`/`limit7d`/`monthTotal`/`monthCode`）与加油包余额 |
| `GET` | `/api/v1/oauth/userinfo` | `query: provider?` | `{ kind: "ok", userInfo }` 或 `{ kind: "error", message, status? }` | 账号资料 |
| `GET` | `/api/v1/remote-control` | — | `{ enabled, state, url?, device_id?, device_name?, error?, conflict? }` | 本机远程控制隧道状态 |
| `POST` | `/api/v1/remote-control` | `{ enabled: boolean }` | 同上 | 启停本机远程控制隧道 |
| `GET` | `/api/v1/remote-control/devices` | — | `{ devices, max_devices? }` | 经宿主机代理获取设备列表 |
| `PATCH` | `/api/v1/remote-control/devices/{id}` | `{ alias: string }` | `{ ok: true }` | 代理重命名设备 |
| `POST` | `/api/v1/remote-control/devices/{id}/deactivate` | — | `{ ok: true }` | 代理下线设备 |
| `DELETE` | `/api/v1/remote-control/devices/{id}` | — | `{ ok: true }` | 代理删除设备 |

### 6.3 工作区与目录选择（`workspaces` & host `fs`）

| 方法 | 路径 | 关键入参 / 请求体 | 响应 `data` | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/workspaces` | `query: hosts=include?` | `{ items: WorkspaceItem[] }` | 列出已注册工作区（含 SSH 主机项目，带 `host_id`） |
| `POST` | `/api/v1/workspaces` | `{ root, name?, additional_dirs?, idempotency_key? }` | `WorkspaceItem` | 注册工作区 |
| `PATCH` | `/api/v1/workspaces/{workspace_id}` | `{ name?, additional_dirs? }` | `WorkspaceItem` | 更新名称或附加目录（全量替换） |
| `DELETE` | `/api/v1/workspaces/{workspace_id}` | — | `{ deleted: true }` | 取消注册（不删除磁盘文件） |
| `POST` | `/api/v1/workspaces/{workspace_id}/primary` | `{ path }` | `WorkspaceItem` | 将附加目录提升为主目录 |
| `GET` | `/api/v1/workspaces/project-config-dirs` | `query: root` | `{ additional_dirs: string[] }` | 读取项目 `local.toml` 声明的附加目录 |
| `GET` | `/api/v1/workspaces/{workspace_id}/trust` | — | `{ trusted: boolean }` | 查询工作区信任状态 |
| `POST` | `/api/v1/workspaces/{workspace_id}/trust` / `untrust` | — | `{ trusted: boolean }` | 授权或撤销工作区信任（控制项目级 MCP 加载） |
| `GET` | `/api/v1/fs:home` | — | `{ home, recent_roots }` | 目录选择器初始目录与最近工作区 |
| `GET` | `/api/v1/fs:browse` | `query: path?` | `{ path, parent, entries: [{ name, path, is_dir: true }] }` | 浏览宿主机目录 |
| `POST` | `/api/v1/fs:mkdir` | `{ path, environment_id? }` | `{ path }` | 按绝对路径创建目录（非递归） |
| `POST` | `/api/v1/fs:suggest` | `{ query, roots, limit?, follow_gitignore?, show_hidden?, include_globs?, exclude_globs?, stream? }` | `{ items: FsSearchHit[], truncated }` | 无会话多根目录文件补全 |
| `POST` | `/api/v1/workspace/fs:list` | `{ workspace, path?, depth?, limit?, show_hidden?, follow_gitignore?, exclude_globs?, allow_ignored_globs?, allow_external_symlinks?, sort?, include_git_status? }` | `{ items, children_by_path?, truncated }` | 无会话工作区目录列举 |
| `POST` | `/api/v1/workspace/fs:search` | `{ workspace, query, limit?, include_globs?, exclude_globs?, follow_gitignore? }` | `{ items, truncated }` | 无会话工作区文件模糊搜索 |
| `POST` | `/api/v1/workspace/fs:suggest` | `{ workspace, query, limit?, follow_gitignore?, show_hidden?, include_globs?, exclude_globs?, stream? }` | `{ items, truncated }` | 无会话工作区 `@` 路径补全 |

### 6.4 会话生命周期、历史与全局检索（`sessions` & `search`）

| 方法 | 路径 | 关键入参 / 请求体 | 响应 `data` | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/sessions` | `workspace_id`, `archived`, `has_prompt`, `busy`, `activity`, `updated_after`, `updated_before`, `sort`, `view=flat\|by_workspace`, `group_page_size`, `include=git`, `fields`, `page_size`, `page_token`, `page`, `before_id`, `after_id`, `include_archive`, `exclude_empty`, `archived_only`, `hosts=include` | 平铺 `{ items, total, has_more, next_page_token?, unavailable_hosts? }` 或分组 `{ groups: [{ workspace_id, sessions, total }], total, has_more, next_page_token?, unavailable_hosts? }` | 全功能会话列表与按工作区聚合 |
| `POST` | `/api/v1/sessions` | `{ title?, cwd?, workspace_id?, metadata?: { cwd? }, agent_config?, environment_id?, environment_cwd? }` | `SessionSummary` | 新建会话（`agent_config.tower_mode=true` 创建期禁止，需创建后经 `/profile` 开启） |
| `GET` | `/api/v1/sessions/{session_id}` | `query: hosts=include?` | `SessionSummary` | 查询单个会话详情 |
| `POST` | `/api/v1/sessions/{session_id}/profile` | `{ title?, metadata?, agent_config?: { model?, thinking?, permission_mode?, plan_mode?, swarm_mode?, tower_mode?, tower_base?, goal_objective?, goal_control? } }` | `{ session, agent }` | 更新标题、元数据及主 Agent 运行参数（`profile` 不可变更；`goal_control` 为 `pause\|resume\|cancel\|edit`）。返回的 `agent` 是配置与生命周期摘要，Goal、Todo 和 Context 由独立 WS 帧提供。 |
| `POST` | `/api/v1/sessions/{session_id}/title/generate` | `{ force?, source?: "user_prompts"\|"first_turn"\|"digest" }` | `{ title }` | 智能生成会话标题 |
| `GET` | `/api/v1/sessions/{session_id}/agents/{agent_id}/turns` | `query: before_ordinal?, page_size?` | `{ turns: Turn[], has_more }` | 获取指定 Agent（主 Agent 为 `main`、子 Agent 或 `:btw` 侧边 Agent）历史 Turn 分页（旧到新，单页 ≤ 1 MiB） |
| `GET` | `/api/v1/sessions/{session_id}/warnings` | — | `{ warnings: [{ code, message, severity }] }` | 会话告警（如超大 `AGENTS.md`） |
| `GET` | `/api/v1/sessions/{session_id}/environment` | — | `{ workspace_id, environment_id, cwd? }` | 主 Agent 环境绑定 |
| `GET` | `/api/v1/sessions/{session_id}/environments` | — | `{ environments: [{ environment_id, type, status, connect_error? }] }` | 会话可用环境列表（`local`/`ssh`/`docker`/`command`） |
| `POST` | `/api/v1/sessions/{session_id}/rating` | `op: evaluate\|shown\|respond\|abandon` | `{ appearance? }` | 会话体验评价反馈 |
| `POST` | `/api/v1/sessions/{session_id}:cancel` | `{ agent_id?, include_background? }` | `{ cancelled: boolean }` | 中断运行中的 Turn（可指定 Agent 与后台任务） |
| `POST` | `/api/v1/sessions/{session_id}:wait` | `{ timeout_ms? (0-60000) }` | `{ session }` | 长轮询等待会话进入空闲 |
| `POST` | `/api/v1/sessions/{session_id}:archive` | — | `{ archived: true }` | 归档单条会话 |
| `POST` | `/api/v1/sessions/{session_id}:delete` | — | `{ deleted: true }` | 永久删除会话 |
| `POST` | `/api/v1/sessions/{session_id}:reload` | — | `SessionSummary` | 重新加载磁盘配置、插件、Skills 与 AGENTS.md |
| `POST` | `/api/v1/sessions/{session_id}:takeover` | — | `{ taken_over: true }` | 接管残留写锁（用于处理 `40931`） |
| `POST` | `/api/v1/sessions:archive` / `:restore` | `{ ids: string[] }`（≤ 5000） | `{ results: [{ id, ok, error? }], succeeded, failed }` | 批量归档 / 批量恢复 |
| `POST` | `/api/v1/sessions/{session_id}:btw` *(冒号动作分发器)* | — | `{ agent_id }` | **只读侧边提问（Side Chat）**：派生仅含 `Read`/`Grep`/`Glob` 权限的子 Agent，随后用 WS `subscribe(session_id, [agent_id])` 订阅流式对话 |
| `POST` | `/api/v1/sessions/{session_id}:fork` *(冒号动作分发器)* | `{ title?, metadata?, turn_index? }` | `SessionSummary` | 分叉复制会话 |
| `POST` | `/api/v1/sessions/{session_id}:compact` *(冒号动作分发器)* | `{ instruction? }` | `{}` | 触发上下文手动压缩 |
| `POST` | `/api/v1/sessions/{session_id}:undo` *(冒号动作分发器)* | `{ turn_id, agent_id? }` | `{ removed_turn_ids: string[] }` | 撤销指定 Turn 及后续 Turn（不回滚磁盘文件） |
| `POST` | `/api/v1/sessions/{session_id}:restore` *(冒号动作分发器)* | — | `SessionSummary` | 恢复单条已归档会话 |
| `POST` | `/api/v1/sessions/{session_id}:abort` *(冒号动作分发器)* | — | `{ aborted: true }` | 兼容中止主 Agent 当前 Turn |
| `POST` | `/api/v1/search` | `{ query, mode?, op?, container?, role?, start_time?, end_time?, sort?, page_size?, page_token? }` | `{ items, has_more, page_token?, incomplete?, index_state }` | 跨会话全文搜索，`page_size` 为 `1..50` |

### 6.5 对话发送、排队转向与权限审批/提问（`prompts` & `interactions`）

电脑工作区文件使用 `{ type: "file", path }`。已上传文件使用 `{ type: "file", file_id }`。`path` 与 `file_id` 提供时均须为非空字符串。

| 方法 | 路径 | 关键入参 / 请求体 | 响应 `data` | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/sessions/{session_id}/prompts` | — | `{ active, queued }` | 获取当前运行及排队中的 Prompt |
| `POST` | `/api/v1/sessions/{session_id}/prompts` | `{ content: ContentPart[], agent_id?, prompt_id?, skills?, model?, thinking?, permission_mode?, swarm_mode?, disabled_tools?, metadata? }` | `{ prompt_id, user_message_id, status, content, created_at, metadata? }` | 提交用户消息（支持文本、图片/视频/文件附件与捆绑 Skill 激活） |
| `POST` | `/api/v1/sessions/{session_id}/steer` | 同 `/prompts` 请求体 | 同上 | 直接向运行中 Turn 注入转向引导消息 |
| `POST` | `/api/v1/sessions/{session_id}/prompts:steer` | `{ prompt_ids: string[] }` | `{ steered: true, prompt_ids }` | 将已排队 Prompt 立即转向注入运行中 Turn |
| `POST` | `/api/v1/sessions/{session_id}/prompts/{prompt_id}:abort` | — | `{ aborted: boolean }` | 中止指定 Prompt（经 `prompts/{tail}` 分发，同样支持 `{prompt_id}:steer`） |
| `GET` | `/api/v1/sessions/{session_id}/interactions` | — | `{ items: Interaction[] }` | 拉取当前待处理的权限审批与结构化提问列表（重连/冷启动补齐） |
| `POST` | `/api/v1/sessions/{session_id}/interactions/{interaction_id}` | 审批：`{ kind: "approval", decision: "approved"\|"rejected"\|"cancelled", scope?: "session", feedback?, selected_label? }`<br>提问：`{ kind: "question", answers?, dismissed?: true, method? }` | `{ outcome, ended_at }` | 响应审批（含 Plan 审阅 `selected_label`）或结构化提问（`single` / `multi` / `other` / `multi_with_other` / `skipped`） |

### 6.6 会话文件系统、Git / PR 与回合文件历史（`fs` & `file-history`）

全部会话内文件操作经 `POST /api/v1/sessions/{session_id}/fs:{action}` 分发（OpenAPI 对应 `POST /api/v1/sessions/{session_id}/{tail}`）：

| 动作路径后缀 | 关键请求字段 | 响应 `data` 摘要 | 说明 |
| :--- | :--- | :--- | :--- |
| `fs:list` | `path?`, `depth?(1-10)`, `limit?(1-1000)`, `show_hidden?`, `follow_gitignore?`, `exclude_globs?`, `allow_ignored_globs?`, `allow_external_symlinks?`, `sort?`, `include_git_status?` | `{ items: FsEntry[], children_by_path?, truncated }` | 目录列举与右侧文件树 |
| `fs:list_many` | `paths: string[]` + 同 `fs:list` 选项 | `{ results, truncated_paths, partial_errors }` | 批量目录列举 |
| `fs:read` | `path`, `offset?`, `length?(≤10MiB)`, `encoding?("auto"\|"utf-8"\|"base64")`, `allow_external_symlinks?` | `{ path, content, encoding, size, truncated, etag, mime, language_id?, line_count?, is_binary }` | 分片读取文本/代码/Base64 预览 |
| `fs:stat` / `fs:stat_many` | `path` / `paths` | `FsEntry` / `{ entries }` | 文件元信息查询 |
| `fs:mkdir` | `path`, `recursive?` | `FsEntry` | 工作区内新建目录 |
| `fs:search` | `query`, `limit?(1-200)`, `include_globs?`, `exclude_globs?`, `follow_gitignore?` | `{ items: [{ path, name, kind, score, match_positions }], truncated }` | `@` 文件引用与工作区模糊搜索 |
| `fs:grep` | `pattern`, `regex?`, `case_sensitive?`, `include_globs?`, `exclude_globs?`, `follow_gitignore?`, `max_files?`, `max_matches_per_file?`, `max_total_matches?`, `context_lines?(0-10)` | `{ files: [{ path, matches: [{ line, col, text, before, after }] }], files_scanned, truncated, elapsed_ms }` | 代码全文检索 |
| `fs:git_status` | `root?`, `paths?`, `include_pull_request?` | `{ branch, ahead, behind, entries, additions, deletions, pullRequest }` | Git 变更状态、增删行统计与关联 PR |
| `fs:git_status:batch` | `roots: string[]`(1-32), `include_pull_request?` | `{ results, errors }` | 多仓库批量 Git 状态 |
| `fs:pull_request` / `:batch` | `root?` / `roots` | `{ number, state, url } \| null` / `{ results, errors }` | 分支关联 PR 状态 |
| `fs:diff` | `path`, `root?` | `{ path, diff, truncated }` | 单文件 Unified Diff |
| `fs:open` / `fs:open-in` / `fs:reveal` | `path`, `line?`, `app_id?` | `{ opened }` / `{ revealed }` | 宿主机桌面应用打开/定位（仅 `local` 环境有效，移动端按需隐藏或作为远程在电脑打开动作） |
| `GET .../file-history/changes` | `query: turn_number` | `{ changes: [{ path, status, additions, deletions, binary?, oversize? }], recorded }` | 单回合改动文件清单 |
| `GET .../file-history/content` | `query: turn_number, path, phase?("before"\|"after")` | `{ content: { version, content?, binary? } }` | 回合快照前后文件内容 |

CLI `2.4.1` 的文件历史请求使用 `turn_id`，阶段为 `start` / `end`，不是主基线的 `turn_number` 与 `before` / `after`。客户端仅对探测为 `legacy_2_4` 的宿主发送旧字段。其 `content` 响应可能为 `null`，表示该回合没有可用的文件快照，不应按缺失字段回退读取错误内容；此时映射为 `version: 0` 且不含 `content` / `binary`。保留旧 transcript 显式声明的 `agent` 类型及 `turn_id` 对应的回合号（`t<N>` 与数字 `<N>` 在客户端统一按数字回合键归一），`aborted` / `cancelled` 归约为中断而不是成功。

### 6.7 二进制上传、下载与导出端点（公网 Cookie 强制约束）

> **鸿蒙端关键约束（Phase 4 / Phase 5 必读）**：在公网中转模式 `https://code-rc.kimi.com/devices/{deviceId}/...` 下，下列全部二进制下载与导出接口**必须携带 `Cookie: code-rc-session=<...>`**。HarmonyOS 原生 `Image(url)` 组件默认不会自动注入应用侧 `AssetStoreKit` 中保存的 HttpOnly Cookie，**严禁将远程 URL 直接传入 `Image(url)` 裸加载**。必须先通过 `RcpClient`（注入 `Cookie: code-rc-session`）拉取字节流至内存（创建 `image.PixelMap`）或写入应用私有沙箱缓存文件后再交给 `Image` / PDF / 代码预览组件。

| 方法 | 路径 | 请求 / 响应类型 | Range (206) | ETag (304) | 错误返回语义 |
| :--- | :--- | :--- | :---: | :---: | :--- |
| `POST` | `/api/v1/files` | 请求 `multipart/form-data`；响应 JSON 信封 `{ id, name, media_type, size, created_at, expires_at? }` | — | — | HTTP 200 信封 |
| `DELETE` | `/api/v1/files/{file_id}` | 响应 JSON 信封 `{ deleted: true }` | — | — | HTTP 200 信封 |
| `GET` | `/api/v1/files/{file_id}` | 响应 `application/octet-stream`（已上传附件下载） | 支持 | 否（下发 ETag 但忽略 `If-None-Match`） | 真实 4xx/500 + 信封 Body |
| `GET` | `/api/v1/sessions/{session_id}/fs/{path}:download` | 响应 `application/octet-stream`（会话工作区文件下载，可选 `query: allow_external_symlinks`） | 支持 | 支持 | 真实 4xx/500 + 信封 Body |
| `GET` | `/api/v1/fs:content` | `query: path, environment_id?`；响应原生文件字节流 | 支持 | 支持 | 真实 4xx/500 + 信封 Body |
| `GET` | `/api/v1/sessions/{session_id}/media/{file_id}` | 响应会话已提交/暂存的 Prompt 媒体二进制流 | 支持 | — | 真实 404 + 信封 Body |
| `POST` | `/api/v1/sessions/{session_id}/export` | 请求 `{ web_log?, desktop? }`；响应 zip 二进制流 `kimi-session-<id>.zip` | 否 | 否 | HTTP 200 信封 |

### 6.8 设置中心、模型/供应商、MCP、Skills、插件、能力与 SSH 主机

| 资源域 | 端点清单 | 核心用途与关键字段 |
| :--- | :--- | :--- |
| **全局配置** | `GET /api/v1/config`<br>`POST /api/v1/config` | 读写全局配置（Merge 语义；`POST` 广播全局 `config` WS 帧）。包含 `providers`（脱敏 `has_api_key`）、`default_provider`、`default_model`、`models`、`thinking`、`plan_mode`、`yolo`、`default_permission_mode`、`default_plan_mode`、`auto_session_title`、`permission`、**`hooks`**、`services`、`merge_all_available_skills`、`extra_skill_dirs`、`loop_control`、`background`、`subagent`、`secondary_model`、`experimental`、`telemetry`、`disable_feedback_survey`、`raw`。 |
| **客户端远控规则** | `GET /api/v1/client-configs/model_switch_confirm` *(2.7.2 实测)* | 返回 `{ name, config: { enable, rules: [{ from, to, session_type, hint: { en, zh }, warning?: { en, zh } }] } }`，驱动跨代模型切换确认弹窗（新建 / 压缩 / 直接继续）。 |
| **模型与供应商** | `GET /api/v1/models`<br>`POST /api/v1/models/{model_id}:set_default`<br>`GET/POST /api/v1/providers`<br>`GET/PUT/DELETE /api/v1/providers/{id}`<br>`POST /api/v1/providers/{id}:refresh`<br>`POST /api/v1/providers:{refresh\|refresh_oauth\|import_catalog\|import_registry}`<br>`GET /api/v1/catalog/providers[/{catalog_id}]` | `GET /api/v1/models` 返回 `capabilities`（如 `["thinking", "always_thinking"]` — K3.1 Pro 等强制思考模型以此判定禁用关闭思考开关）、`support_efforts`、`default_effort`、`upgrade`。`model_id` 含 `/` 时路径须 URL 编码。`DELETE /providers/{id}` 返回 `204`。 |
| **Skills & Tools** | `GET /api/v1/sessions/{id}/skills`<br>`GET /api/v1/workspaces/{id}/skills`<br>`POST /api/v1/sessions/{id}/skills/{name}:activate`<br>`GET /api/v1/tools?session_id=...` | 会话/工作区可用 `/` Skills 目录与激活（支持 `path`/`args`/`prompt_id`/`attachments`）；工具列表含 `source` (`builtin`/`skill`/`mcp`) 与 `active`。 |
| **MCP 管理与 OAuth（2.7.2 收拢至 `/api/v1/mcp/*`）** | `GET/POST /api/v1/mcp/servers`<br>`GET/PUT/DELETE /api/v1/mcp/servers/{name}`<br>`POST /api/v1/mcp/servers:inspect`<br>`POST /api/v1/mcp/servers:test`<br>`GET /api/v1/mcp/auth-statuses`<br>`POST /api/v1/mcp/auth:begin`<br>`POST /api/v1/mcp/auth:complete`<br>`POST /api/v1/mcp/auth:cancel`<br>`POST /api/v1/mcp/auth:reset` | 支持 `stdio` / `http` / `sse` 三种传输配置。创建请求顶层包含 `name` 和传输配置。草稿测试的 `server` 直接包含传输配置。`auth:begin` 和 `auth:reset` 在请求顶层传 locator，`global` 使用 `name`，`plugin` 使用 `plugin_id` 与 `server_name`。`servers:inspect` 批量探测定位器（`global` / `plugin`）的脱敏配置与 OAuth 状态；`auth:begin` 返回 `authorization-required`（含 `flow_id`, `authorization_url`）或 `already-authorized`，配合 `:complete`/`:cancel`/`:reset` 完成远端 OAuth 授权闭环。 |
| **内建能力与插件** | `GET /api/v1/capabilities[/{capability_id}]`<br>`POST /api/v1/capabilities/{capability_id}:install`<br>`GET/POST /api/v1/plugins`<br>`GET /api/v1/plugins/marketplace`<br>`POST /api/v1/plugins/preview`<br>`GET /api/v1/plugins/{id}`<br>`POST /api/v1/plugins/{id}:{enable\|disable\|remove}` | `capabilities` 返回 `kimi-webbridge`（浏览器扩展）与 `kimi-cu` 的分层就绪状态 `state`（`not_installed`/`partial`/`ready`/`unsupported`）、诊断 `steps` 与后台安装进度 `install`（实时通过 WS `event.capability.changed` 推送）。 |
| **SSH 远程主机（2.7.2 新增）** | `GET /api/v1/hosts`<br>`PUT/DELETE /api/v1/hosts/{id}`<br>`GET /api/v1/hosts:ssh-hosts`<br>`POST /api/v1/hosts:test`<br>`POST /api/v1/hosts:connect`<br>`POST /api/v1/hosts:copy-providers`<br>`ANY /api/v1/hosts/{id}/proxy[/{*}]` | 读取本机 `~/.ssh/config` 别名、连通性与远端版本检测、按需建连、将本机自定义模型供应商复制到远端 SSH 主机，以及全方法代理透传。状态变更实时广播 `event.host.changed`。 |

---

## 7. WebSocket 全量 28 帧协议契约（Desktop `2.7.2` AsyncAPI 3.1.0）

连接地址：`wss://code-rc.kimi.com/devices/{deviceId}/api/v1/ws`（公网模式无 subprotocol，靠 Cookie 鉴权）。

### 7.1 上行命令帧（Client -> Server，共 7 种）

| # | AsyncAPI 键名 | 线协议 `type` | 必填字段 | 可选字段 | 行为语义 |
| :---: | :--- | :--- | :--- | :--- | :--- |
| 1 | `subscribe` | `subscribe` | `request_id`, `session_id` | `agent_ids?: string[]` | 订阅会话（默认 `["main"]`，重复调用可追加子 Agent 或 `:btw` Agent）。先回 `response`，随后下发 `turns`（或 `turns.failed`）、`agent`、`context`、`goal`、`todo`、`task.list` 及所有待处理 `interaction` |
| 2 | `unsubscribe` | `unsubscribe` | `request_id`, `session_id` | `agent_ids?: string[]` | 退订指定 Agent；省略 `agent_ids` 或移空时整会话退订 |
| 3 | `task_watch` | `task.watch` | `request_id`, `session_id`, `agent_id`, `task_id` | `since_offset?: int`, `tail_bytes?: int (1..1048576)` | 订阅单任务 UTF-8 输出流（不要求先订阅会话；默认 `tail_bytes=32KiB`，已结束任务亦可回看）。`since_offset` 使用已收输出的字节末尾，即最近接受片段的 `offset` 加 UTF-8 字节长度。 |
| 4 | `task_unwatch` | `task.unwatch` | `request_id`, `session_id`, `agent_id`, `task_id` | — | 停止接收该任务输出流 |
| 5 | `task_stop` | `task.stop` | `request_id`, `session_id`, `agent_id`, `task_id` | — | 中止运行中任务，`response.task` 返回最新终态 |
| 6 | `task_background` | `task.background` | `request_id`, `session_id`, `agent_id`, `task_id` | — | 将前景工具等待的任务转为后台持续执行（不可转后台时返回 `40933` 并附 `task` 状态） |
| 7 | `pong` | `pong` | — | — | 回复服务端 `ping`（唯一不带 `request_id` 的上行帧） |

### 7.2 下行响应、心跳与全局事件帧（Server -> Client，第 8–10 种）

| # | AsyncAPI 键名 | 线协议 `type` | 核心字段 | 语义与客户端处理 |
| :---: | :--- | :--- | :--- | :--- |
| 8 | `response` | `response` | `request_id`, `code`, `msg?`, `task?` | 上行命令确认，`code=0` 成功；`task.watch`/`task.stop`/`task.background` 携带任务完整状态 |
| 9 | `ping` | `ping` | — | 每 10s 发送一次，客户端须立即回 `pong` |
| 10 | `session_event` | `session` / `workspace` / `config` / `invalidated` / `event.capability.changed` / `event.host.changed` | 均含 `event_created_at`：<br>• `session`: `{ change: created\|updated\|archived\|restored\|deleted, session }`<br>• `workspace`: `{ change: created\|updated\|deleted, workspace }`<br>• `config`: `{ config, warnings? }`<br>• `invalidated`: `{ kind: models\|plugins }`<br>• `event.capability.changed`: `{ capability_id, install }`<br>• `event.host.changed`: `{ hosts }` | 无需 `subscribe`，推送给所有在线连接，用于驱动多电脑会话侧边栏、配置同步、能力安装进度条与 SSH 主机状态灯实时刷新 |

### 7.3 下行会话交互、任务与 Agent 运行态帧（Server -> Client，第 11–18 种）

| # | AsyncAPI 键名 | 线协议 `type` | 核心字段 | 语义与客户端处理 |
| :---: | :--- | :--- | :--- | :--- |
| 11 | `interaction` | `interaction` | `session_id`, `agent_id`, `event_created_at`, `interaction_id`, `status(pending\|ended)`, `outcome?`, `ended_at?`, `tool_call_id?`, `kind("approval"\|"question")`, `request`, `response?` | 订阅会话后自动重放所有 `pending` 项；处理完毕后会下发 `status="ended"` 终帧关闭审批条/提问弹窗 |
| 12 | `task_list` | `task.list` | `session_id`, `agent_id`, `tasks: TaskState[]` | 首次订阅 Agent 时下发，整体替换客户端该 Agent 运行中任务表 |
| 13 | `task` | `task` | `session_id`, `agent_id`, `event_created_at` + 全量任务字段（`task_id`, `kind`, `status`, `outcome?`, `phase?`, `detached`, `description?`, `child_agent_id?`, `parent_tool_call_id?`, `swarm_index?`, `command?`, `started_at?`, `ended_at?`, `result_summary?`, `error?`, `state_reason?`, `model?`, `thinking?`） | 任务每次变化推送完整快照；`status="ended"` 为最后一帧 |
| 14 | `task_output` | `task.output` | `session_id`, `agent_id`, `task_id`, `offset`, `text` | 仅推送给 `task.watch` 监听者，`offset` 为 UTF-8 字节偏移量，用于远程终端增量拼接与断线续传 |
| 15 | `agent` | `agent` | `session_id`, `agent_id`, `event_created_at`, `status(idle\|running\|ended)`, `compacting`, `model?`, `thinking?`, `permission_mode?(manual\|yolo\|auto)`, `plan_mode`, `swarm_mode`, `tower_mode` | 完整替换客户端 Agent 运行态与模式开关 |
| 16 | `context` | `context` | `session_id`, `agent_id`, `event_created_at`, `context_tokens`, `max_context_tokens?` | 上下文窗口占用量（已节流，仅最新值有效） |
| 17 | `goal` | `goal` | `session_id`, `agent_id`, `event_created_at`, `goal?: { objective, status(active\|paused\|blocked\|complete), completion_criterion?, turns_used, tokens_used, wall_clock_ms }` | 主 Agent Goal 进度条快照；无 Goal 时省略 `goal` 字段 |
| 18 | `todo` | `todo` | `session_id`, `agent_id`, `event_created_at`, `items: [{ title, status(pending\|in_progress\|done) }]` | Agent Todo 列表全量替换（含 undo 回退） |

### 7.4 下行对话 Turn / Item 流式协议帧（Server -> Client，第 19–28 种）

| # | AsyncAPI 键名 | 线协议 `type` | 核心字段 | 语义与客户端归约规则 |
| :---: | :--- | :--- | :--- | :--- |
| 19 | `turns` | `turns` | `session_id`, `agent_id`, `event_created_at`, `turns: Turn[]`, `has_more` | 订阅或重连后下发最新一页（最多 10 个 Turn 且 ≤ 1 MiB），直接替换客户端对应窗口 |
| 20 | `turns_removed` | `turns.removed` | `session_id`, `agent_id`, `event_created_at`, `turn_ids: string[]` | `:undo` 或清空上下文后按 `turn_id` 删除本地 Turn |
| 21 | `turns_failed` | `turns.failed` | `session_id`, `agent_id`, `event_created_at`, `code`, `msg` | Agent 对话加载失败通知（Agent 仍保持订阅状态） |
| 22 | `turn` | `turn.started` / `turn.ended` | `session_id`, `agent_id`, `event_created_at`, `turn`（**不含 `items`**） | 替换对应 `turn_id` 元数据，保留其已有 `items` 数组；`turn.ended` 可能在终态修正时再次推送 |
| 23 | `turn_updated` | `turn.updated` | `session_id`, `agent_id`, `event_created_at`, `turn_id`, `step?`, `retry?` | `step` 按 `index` 写入 `turn.steps`；`retry` 存在则更新重试提示，缺失则清空重试状态 |
| 24 | `item` | `item.started` / `item.ended` | `session_id`, `agent_id`, `event_created_at`, `turn_id`, `item`（6 种变体：`user_message` / `assistant_message` / `reasoning` / `tool_call` / `notification` / `system`） | 按 `item_id` 原位替换，不存在则追加至目标 Turn。非流式项（如 `user_message`）仅发 `item.ended`；流式项直到 step 落盘才发 `item.ended` |
| 25 | `item_updated` | `item.updated` | `session_id`, `agent_id`, `event_created_at`, `turn_id`, `item_id`, `set` | 对运行中 `tool_call` 执行浅合并（如 `stage` 由 `input` -> `awaiting_approval` -> `executing`、更新 `display` / `task_id` / `interaction_id` / `agent_refs`） |
| 26 | `item_delta` | `item.delta` | `session_id`, `agent_id`, `event_created_at`, `turn_id`, `item_id`, `field("text"\|"input_text"\|"output")`, `delta` | 流式文本增量追加。**客户端须经 16ms `FrameBatcher` 按 `(turn_id, item_id, field)` 合并后再一次性写入 `@Trace` 字段，保障 120Hz 零丢帧** |
| 27 | `item_removed` | `item.removed` | `session_id`, `agent_id`, `event_created_at`, `turn_id`, `item_id` | 移除被废弃的运行中 Item（例如请求重试重启当前 step） |
| 28 | `notice` | `notice` | `session_id`, `agent_id`, `event_created_at`, `level("info"\|"warning"\|"error")`, `title`, `detail?`, `code?` | 瞬态实时提示（如 `compaction.cancelled`），不计入 Turn 历史、订阅时不重放 |

#### 7.4.1 `ExitPlanMode` Plan 审阅卡结构约定

当 `tool_call` 的 `name === "ExitPlanMode"` 时，其 `display` 携带强类型审阅载荷：
`{ kind: "plan_review", plan: string, path?: string, options: [{ label, description }], review: { state: "pending" | "approved" | "rejected" | "cancelled", selected_option?: string, feedback?: string } }`。  
用户审批时通过 `POST /api/v1/sessions/{session_id}/interactions/{interaction_id}` 回传 `decision`、`selected_label` 与 `feedback`。

---

## 8. 能力位探测与优雅降级约定（内置浏览器与交互式 PTY 终端）

经公网 `code-rc.kimi.com` 代码级与实时 DOM 双重确证，桌面端内置浏览器（`browser`）与原生交互式终端（`term`）均仅通过 Electron 本地 IPC（`window.kimiDesktop`）提供，**当前公网 `2.7.2` 远程协议未开放对应 HTTP/WS 接口**。

客户端统一通过响应式 `ServerCapabilities` 汇总能力位，并用 `CapabilityAvailability = 'available' | 'demo_only' | 'unsupported_remote'` 驱动 UI 无缝适配：

| 能力位 | 真实公网连接 (`live_relay`) | 本地演示模式 (`mock_demo`) | 鸿蒙端 UI 与交互降级策略 |
| :--- | :---: | :---: | :--- |
| `taskOutputStream`（Shell/子任务实时日志流） | `'available'` | `'available'` | 100% 走真实 WS `task.watch` / `task.output` / `task.unwatch` / `task.stop` / `task.background`，承载右侧工作区「远程终端」主视图，并支持快捷命令发送至当前会话 |
| `interactiveTerminal`（纯交互式 PTY） | `'unsupported_remote'` | `'demo_only'` | 真实模式下自动切换至「实时任务日志流 + 快捷指令发送」视图，并在顶部胶囊轻提示「公网远程暂不支持交互式 PTY，当前展示远端实时任务输出流」；待官方服务端开放 PTY WS 后仅改能力探测与实现层即可无缝激活 |
| `remoteBrowser`（桌面内置浏览器画面与元素标注） | `'unsupported_remote'` | `'demo_only'` | **演示模式**：完整呈现地址栏、视口切换（Mobile/Desktop）、手动接管与点击元素标注回传，确保功能展示与华为应用市场审阅闭环。<br>**真实模式**：不发起无效接口请求，展示清晰说明卡「当前 Kimi Code 远程服务未开放桌面内置浏览器远端画面，可在电脑端查看或点击用本机 ArkWeb 打开目标链接」，同时在 `IRemoteDataSource` 保留完整控制方法契约 |
| `sideChatBtw`（只读侧边提问） | 按 `meta.features` 中 `btw === 'Active'` 判定 | `'available'` | 基于 `POST /sessions/{id}:btw` + WS `subscribe(sessionId, [agentId])` 真实运行 |
| `sshHosts`（SSH 远程主机与代理） | `protocolTier === 'v2_7'` 即 `'available'` | `'available'` | 展示 SSH 主机状态与远端工作区/会话，并经第 3 层路由透传 |
| `kimiWebBridge` / `kimiCu` | 按 `GET /api/v1/capabilities` 返回 `state` 实时映射 | `'available'` | 设置中心展示宿主机分层诊断步骤 `steps` 与远程一键 `:install` 进度 |

---

## 9. Desktop 1.5.1 对照下的扩展接口与兼容规则

### 9.1 空请求体 `POST` 415 铁律

Server `2.8.x` 对所有无入参的动作型 `POST`（如 `:btw`、`agents/{agent_id}:close`、`:cancel-prompt-prediction`、`plugins/{id}:enable|disable`、`hosts:copy-providers` 等）严格校验 `Content-Type: application/json`。`RcpClient.requestDeviceEnvelope` 在 `method === 'POST'` 且无自定义 `body` 时统一补发 `'{}'` 与 `Content-Type: application/json`，杜绝 HTTP `415 Unsupported Media Type`。

### 9.2 实验室、设置与扩展新增路由

| 路由 | 方法 | 语义与客户端处理 |
| :--- | :---: | :--- |
| `/api/v1/sessions/{id}:btw` 与 `/api/v1/sessions/{id}/agents/{agent_id}:close` | `POST` | 创建或关闭只读侧边提问代理。创建返回 `agent_id`。关闭请求固定发往创建时绑定的账号和目标，待关闭对账见 §9.4。 |
| `/api/v1/sessions/{id}:predict-prompt` 与 `:cancel-prompt-prediction` | `POST` | 下一句提示词预测（请求体 `{ prediction_id, expected_turn_id }`）。仅在 `experimental_flags.prompt_prediction === true`、主回合正常 `turn.ended` 回落 `idle`、空输入且无附件、未开启 `Plan`/`Goal`、无待审批/待回答时触发；用户键入、切会话、发新消息或关闭实验开关时立即取消在途预测。旧宿主返回 `404/405` 自动静默降级。 |
| `/api/v1/sessions/{id}/context/summary`、`/context/items`、`/context/items/{item_id}` | `GET` | 上下文用量占比与逐条明细查看（支持 `agent_id`、`role`、`offset`、`limit` 分页及工具定义折叠）；旧宿主 `404/405` 映射为 `CAPABILITY_UNSUPPORTED`，仅客户端实验室显式开启后按需拉取。 |
| `/api/v1/config` | `GET`/`POST` | 补齐 2.8 配置字段：`experimental`（`notify_user`、`prompt_prediction`）、`telemetry`、`feedback`、`secondary_model`、`default_permission_mode`、`title_generation`。同宿主机并发写入按队列串行化，入队冻结目标/代次防切电脑串写，写回 `secondary_model.default_model` 前重新读取配置，只修改 `default_model` 并保留最新 `models` 池。手机端仅允许池内选择；更新 `experimental.prompt_prediction` 后即时同步缓存能力位与 `hostMeta`（不误覆盖无关字段写入）。 |
| `/api/v1/mcp/servers/{name}` | `PUT` | 在线编辑已有 MCP 服务器配置（支持可选 `?cwd=...`，`stdio` 启动参数按行无损往返，保留含空格参数）。 |
| `/api/v1/sessions/{id}/fs:grep` | `POST` | 工作区代码全文检索（`{ pattern, regex, case_sensitive, path? }`），返回命中文件行、扫描数、截断标记与耗时。 |
| `/api/v1/hosts:copy-providers` | `POST` | 将主宿主机已配置的模型供应商一键同步至指定 SSH 主机（`{ id }`）。 |
| `/api/v1/plugins`、`/plugins/marketplace`、`/plugins/{id}:enable\|disable`、`DELETE /plugins/{id}` | `GET`/`POST`/`DELETE` | 已安装插件与插件市场浏览、安装（带 `expected_version` / `expected_sha256`）、启停与卸载。 |

### 9.3 协议前向兼容 3 条护栏与智能 UI（Smart UI）预留

1. **主版本号升级提示**：比较 `GET /api/v1/meta` 的 `kimi_agent_protocol_version` 主版本号；高于客户端支持主版本时展示轻量可收起横幅（`ProtocolUpgradeNoticeBanner`），提示功能可能降级但不阻断连接。
2. **未知消息/展示载荷与 Smart UI 沙箱预留**：未知 `TurnItem.type` 与未知 `tool_call.display.kind` 保留 `rawType` / `rawItemJson` / `displayRawJson` 统一映射为只读 `SmartUiPayload`；针对明确的 `mermaid` / `svg` / `html` 代码块或展示载荷，提供单实例离线隔离 `ArkWeb` 预览窗（`SmartUiSandboxSheet`：HTML/SVG 禁用脚本且 `script-src 'none'`，Mermaid 仅运行内置离线渲染器并用函数式替换注入图源，统一 `blockNetwork(true)` + 单次 `loadData` 导航闸门拦截全部外链）。
3. **未知或残缺交互不可批准**：未知 `interaction.kind`、缺少 `request` 或 `toolName`+`action` 均为空白的 `approval`、以及 `questions` 为空的 `question`，一律判定 `isSupported === false`，保留 `rawKind` / `rawPayloadJson` 并分流至只读兜底列表（`pendingUnsupportedInteractions`），严禁进入审批栏、外屏共享审批态或系统通知直批链路。


### 9.4 侧边提问来源与待关闭对账

- `system` 项的 `kind: "fork_boundary"` 使用 `source`（`btw` 或 `fork`）和 `forked_from.agent_id` 标识来源及父代理。客户端优先读取这两个字段，并兼容旧的 `fork_source` 和 `forked_from_agent_id`。`listSideChatVisibleTurns` 和实时侧聊视图过滤 `fork_boundary`，保留 `compaction` 等其余系统项。界面在用户发出第一问之前保留说明和快捷提问。
- 创建请求冻结原始模式、区域、账号、设备、主机及会话。成功响应中的 `agent_id` 与会话组成关闭句柄索引，句柄持有原目标关闭 URL 和授权校验。若创建响应迟于焦点切换，客户端仍提取 `agent_id` 并尝试在原目标清理。若按会话、代理及可选主机无法唯一定位句柄，`closeAgent` 返回 `false`，请求保持未发送。
- 关闭中的重复调用共享同一请求。原账号不可用、网络异常或成功信封显式返回 `closed: false` 时，进程内保留待关闭句柄。回到原目标、该主机重连或应用回前台时按模式、区域、账号、设备与适用的主机范围重试。必须有原账号授权，本地直连则校验原地址和令牌。关闭成功、`SESSION_NOT_FOUND` 或通用 HTTP/业务 `404` 收敛为 `true`，`AGENT_CANNOT_CLOSE` 收敛为 `false`，这些终态均从待关闭集合移除。

### 9.5 模型思考档位 `ThinkingSpec`

`getThinkingSpec(modelId, hostId?)` 根据对应宿主的模型目录返回 `efforts`、`defaultEffort`、`canDisable`。设置、新建会话和当前会话切模共用这套规则。模型目录的布尔字段 `adaptive_thinking` 在客户端解码为 `adaptiveThinking`。

| 模型目录能力 | 档位规则 | 缺少有效开启档位时 |
| :--- | :--- | :--- |
| `always_thinking` | 允许目录中有效的开启档位，`canDisable=false` | `on` |
| `thinking` 或布尔 `adaptiveThinking === true` | 在有效开启档位之前加 `off`，`canDisable=true` | `off`、`on` |
| 无思考能力或目录缺该模型 | 只提供 `off`，`canDisable=false` | `off` |

有效档位按 `off`、`on`、`low`、`medium`、`high`、`xhigh`、`max` 顺序展示，分别对应「关、开启、低、中、高、超高、最大」。`support_efforts` 用于从目录取可选档位。优先采用可用的 `default_effort`，否则尝试目录原顺序的中间档位，该值不可用时取有效档位列表的中间值。设置页按保存的具体档位核对读回值，例如写入 `medium` 后应读回 `medium`。已有会话缺少思考值时采用当前模型的契约或保留同模型已知值，新会话全局默认值不覆盖已有会话。
