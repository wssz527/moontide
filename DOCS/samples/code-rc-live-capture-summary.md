# `code-rc.kimi.com` 与 Desktop `2.7.2` 实时抓包实测报告（脱敏版）

> 采集时间：2026-11-23  
> 实测目标：`https://code-rc.kimi.com/` 及在线宿主 `kimi-code-desktop/1.4.2`（Server `2.7.2`，`kimi_agent_protocol_version: 1.0.0`）  
> 安全声明：本文档已移除所有真实用户 ID、设备 ID、Cookie 值、本地绝对路径与聊天正文，仅保留协议路径、认证机制、字段结构与能力边界。

---

## 1. 中转平台级认证与 Cookie 规则（Phase 4 `ArkWeb` + `AuthVault` 核心）

实测通过 `https://code-rc.kimi.com/` 登录后，核心鉴权 Cookie 元数据如下：

| Cookie 名称 | Domain | Path | HttpOnly | Secure | SameSite | 持久化 | 说明 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `code-rc-session` | `code-rc.kimi.com`（精确主机） | `/` | **true** | **true** | `Lax` | 有过期时间 | **核心远程控制会话凭证**（海外区对应 `code-rc.kimi.ai`） |
| `bnc-uuid` | `.kimi.com` | `/` | false | false | — | 有过期时间 | 通用设备/访客标识 |
| `sensorsdata2015jssdkcross` | `.kimi.com` | `/` | false | false | — | 有过期时间 | 埋点 SDK Cookie（非业务鉴权） |

> **HarmonyOS 7 Phase 4 关键约束**：`code-rc-session` 设置了 `HttpOnly: true`，前端 JavaScript（`document.cookie`）**无法读取**。`ArkWeb` 登录桥接页必须使用普通（非隐身）WebView，并调用原生 `webview.WebCookieManager.fetchCookieSync('https://code-rc.kimi.com', false)` 提取 HttpOnly Cookie；第二参数 `incognito` 必须与当前 WebView 的隐身状态一致。提取 `code-rc-session` 存入 `@kit.AssetStoreKit` 后再销毁 WebView。

---

## 2. 中转平台级接口（`https://code-rc.kimi.com` / `https://code-rc.kimi.ai`）

> 注意：中转平台级接口返回**裸 JSON**（或 `204 No Content`），**不包裹**单机服务的 `{ code, msg, data, request_id }` 信封；全部使用 `Cookie: code-rc-session=<...>`（前端 `credentials: "same-origin"`）鉴权。

| 方法 | 路径 | 请求体 / 说明 | 实测响应结构 |
| :--- | :--- | :--- | :--- |
| `GET` | `/auth/me` | 校验当前公网登录态 | `200 JSON`：`{ user_id, nickname, avatar, level, user_level_name }` |
| `POST` | `/auth/exchange` | 用 OAuth Token 交换 `code-rc-session` Cookie：`{ access_token, refresh_token, expires_in }` | `204 No Content`（`Set-Cookie: code-rc-session`） |
| `POST` | `/auth/logout` | 注销当前中转会话 | 清除会话 Cookie |
| `GET` | `/v1/remote/devices` | 拉取当前账号绑定的远程电脑列表 | `200 JSON`：`{ devices: RcDevice[], max_devices: 3 }` |
| `PATCH` | `/v1/remote/devices/{deviceId}` | 重命名设备：`{ alias: string }` | `2xx` |
| `POST` | `/v1/remote/devices/{deviceId}/deactivate` | 远程将设备下线（需在本机重新开启恢复） | `2xx` |
| `DELETE` | `/v1/remote/devices/{deviceId}` | 删除设备记录 | `2xx` |

`RcDevice` 实测字段：
```json
{
  "device_id": "<uuid>",
  "alias": "<machine-name>",
  "client_version": "kimi-code-desktop/1.4.2",
  "platform": "darwin",
  "status": "online",
  "local_base_url": "http://127.0.0.1:54764",
  "created_at": "2026-09-04T01:35:04+08:00",
  "updated_at": "2026-11-23T12:57:08+08:00",
  "last_remote_access_at": ""
}
```

### 离线与 HTTP 504 约定
- 设备列表页依据 `device.status !== "online"` 区分在线与离线卡片。
- 进入单机透传路由 `/devices/{deviceId}/api/v1/...` 时，若宿主机休眠、断网或退出，中转网关返回非 200 网关错误（典型为 HTTP `504` / `502` / `503`），客户端 `RcpClient` 与 `RcSocketEngine` 统一将其映射为「电脑休眠 / 离线」友好状态并触发指数退避探活；收到 HTTP `401` 时引导重新登录。

---

## 3. 三层 URL 路由与公网 WebSocket 握手规则

### 3.1 路由拼接（前端源码与实测双重确证）
1. **中转平台层**：`https://code-rc.kimi.com/auth/*`、`https://code-rc.kimi.com/v1/remote/devices*`
2. **单机透传层**：
   - REST：`https://code-rc.kimi.com/devices/{deviceId}/api/v1/...`（单机 URL 入口形如 `https://code-rc.kimi.com/devices/{deviceId}/?rc=1&from=kimi_code_desktop`）
   - WebSocket：`wss://code-rc.kimi.com/devices/{deviceId}/api/v1/ws`
3. **SSH 远程主机代理层（Desktop `2.7.2` 新增）**：
   - REST：`https://code-rc.kimi.com/devices/{deviceId}/api/v1/hosts/{hostId}/proxy/...`

### 3.2 公网 WebSocket 握手鉴权（实测确证）
- **本地直连模式（`kimi web`）**：通过 `Sec-WebSocket-Protocol: kimi-code.bearer.<token>` 传 Bearer Token。
- **公网远程控制模式（`code-rc.kimi.com`）**：`credentialStore.getToken()` 为 `undefined`，客户端建立 `new WebSocket("wss://code-rc.kimi.com/devices/{deviceId}/api/v1/ws")` 时**不携带任何 subprotocol**，纯靠 HTTP Upgrade 请求头中的 `Cookie: code-rc-session=<...>` 完成鉴权。

---

## 4. 版本演进重要发现：Desktop `2.7.2` vs CLI `2.4.1`

本机实测发现正在运行的 **Kimi Code Desktop 1.4.2 内置服务端为 `2.7.2`**（`kimi_agent_protocol_version: "1.0.0"`），与独立 CLI `2.4.1` 相比有重大协议升级；**Phase 1 契约建模应以 `desktop-openapi.json` + `desktop-asyncapi.json`（`2.7.2`）为主基线**，通过 `GET /api/v1/meta` 的 `server_version` / `kimi_agent_protocol_version` 识别服务端能力。

### 4.1 Desktop `2.7.2` 新增/演进的关键 REST 端点（共 101 条规范路径 / 109 处前端调用）
- **会话与按工作区聚合**：
  - `GET /api/v1/sessions?view=by_workspace&group_page_size=5&has_prompt=true&hosts=include`
  - `GET /api/v1/sessions/{session_id}/agents/{agent_id}/turns`（取代旧版 `/messages` 与 `/transcript`）
  - `POST /api/v1/sessions/{session_id}:cancel`、`:compact`、`:fork`、`:undo`、`:restore`、`:archive`、`:delete`、`:reload`、`:takeover`、`:wait`
  - `POST /api/v1/sessions/{session_id}/steer`（或 `/prompts:steer`）、`/prompts/{id}:abort`
- **只读侧边提问（Side Chat）**：
  - `POST /api/v1/sessions/{session_id}:btw` -> 返回 `{ agent_id }`，随后通过 WebSocket 订阅该 `agent_id` 的流式对话
- **权限审批与提问**：
  - `GET /api/v1/sessions/{session_id}/interactions`
  - `POST /api/v1/sessions/{session_id}/interactions/{interaction_id}`（审批请求体 `{ kind: "approval", ... }`；提问请求体 `{ kind: "question", ... }` 或 `{ kind: "question", dismissed: true }`）
- **文件树、`@` 检索与 Git / PR**：
  - `POST /api/v1/sessions/{session_id}/fs:list` / `fs:read` / `fs:grep` / `fs:git_status` / `fs:git_status:batch` / `fs:diff` / `fs:pull_request` / `fs:pull_request:batch`
  - `GET /api/v1/sessions/{session_id}/fs/{path}:download`、`GET /api/v1/sessions/{session_id}/media/{file_id}`
  - `POST /api/v1/workspace/fs:list` / `fs:search` / `fs:suggest`
  - `GET /api/v1/sessions/{session_id}/file-history/changes?turn_number=...` 与 `file-history/content`
- **模型、跨代切换弹窗与思考深度约束**：
  - `GET /api/v1/models`：返回每项含 `capabilities`（如 `["thinking", "always_thinking"]`）、`support_efforts`（如 `["low", "high"]`）、`default_effort`（如 `"max"`）
  - `GET /api/v1/client-configs/model_switch_confirm`：服务端下发的跨代切换提示/警告规则（中英文 `hint` / `warning`）
- **SSH 主机与设置中心**：
  - `GET /api/v1/hosts`、`GET /api/v1/hosts:ssh-hosts`、`PUT/DELETE /api/v1/hosts/{id}`、`POST /api/v1/hosts:test` / `:connect` / `:copy-providers`
  - `GET /api/v1/capabilities`（包含 `id: "kimi-webbridge"` 与 `id: "kimi-cu"` 的就绪状态与分步诊断 `steps`）
  - `GET/POST /api/v1/config`、`GET/POST /api/v1/mcp/servers`、`GET /api/v1/mcp/auth-statuses`、`GET /api/v1/plugins`、`GET /api/v1/oauth/usage`

### 4.2 Desktop `2.7.2` WebSocket 协议（28 种帧，详见 `desktop-asyncapi.json`）
- **订阅与命令响应**：`subscribe` / `unsubscribe`、`response`（按 `request_id` 匹配，`code: 0` 成功；缺失 `request_id` 服务端会以 `1008` 断开）
- **对话与流式增量**：`turns`（最新一页）、`turn`（`turn.started` / `turn.ended`）、`turn_updated`、`turns_removed`、`turns_failed`、`item`（`item.started` / `item.ended`）、`item_delta`（`assistant_message` / `reasoning` / `tool_call` 增量文本）、`item_updated`、`item_removed`
- **状态与任务流**：`agent`（idle/running/compacting、model、thinking effort、permission mode、plan/swarm/tower 开关）、`context`（上下文用量）、`goal`、`todo`、`interaction`（待审批/提问）、`notice`
- **后台命令/子任务实时日志流**：`task_list`、`task`、`task_watch`、`task_unwatch`、`task_output`（UTF-8 字节偏移增量流）、`task_stop`、`task_background`
- **心跳**：`ping` / `pong`

---

## 5. 关键架构边界确证：内置浏览器与交互式 PTY 终端

通过实测在线 `https://code-rc.kimi.com/devices/{deviceId}/` 界面与前端运行逻辑，获得代码级与真机 DOM 双重确证：

1. **公网远程控制界面右侧面板实际暴露的标签页**：`Changes`（Git Diff）、`Files`（文件树与预览）、`Side Chat`（`:btw` 只读侧边提问）以及任务/子 Agent 详情。
2. **内置浏览器（`browser`）与交互式 PTY 终端（`term`）仅通过桌面端 Electron IPC（`window.kimiDesktop`）提供**：
   - 前端判定逻辑：`canOpenBrowser = (window.kimiDesktop?.getBrowserState / browserNavigate / ... 存在)`，`canOpenTerm = (window.kimiDesktop?.createNativeTerminal / nativeTerminalInput / onNativeTerminalOutput ... 存在)`。
   - 官方公网远程控制服务端（`desktop-openapi.json` `2.7.2` / `desktop-asyncapi.json` `2.7.2`）**当前未暴露**浏览器画面流/标注 HTTP/WS 接口或交互式 PTY WebSocket 接口。
3. **鸿蒙端优雅承接策略（供 Phase 1 契约与 Phase 3/5 UI 对齐）**：
   - **远程终端标签页**：在 `IRemoteDataSource` 中基于真实协议 `task_watch` / `task_output` / `task_stop` / `task_background` 承载远端 Shell 任务实时日志流与中断/转后台操作，并提供快捷指令发送到当前会话；对纯交互式 PTY 保留能力探测位（`capabilities.interactiveTerminal`）。
   - **内置浏览器标签页**：在 `IRemoteDataSource` 预留 `capabilities.remoteBrowser` 能力探测接口；Mock 演示模式完整展示交互形态，真实连接在服务端未开放该能力时清晰提示「当前 Kimi Code 远程服务未开放桌面内置浏览器远程画面，可在本机查看或使用移动端 ArkWeb 打开链接」，确保真机不出现死接口或假功能。

---

## 6. 实时抓包响应样本摘要（已脱敏）

完整 13 组实测脱敏样本另存于未跟踪目录 `DOCS/samples/raw-captures/sanitized-live-samples.json`，核心字段摘录如下：

- `GET /api/v1/meta`：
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
    "experimental_flags": {
      "notify_user": true,
      "wait_for": true,
      "tower": true,
      "tool-select": true
    },
    "features": [
      { "name": "skill", "state": "Active", "meta": {} },
      { "name": "btw", "state": "Active", "meta": {} }
    ]
  }
  ```
- `POST /api/v1/sessions/{session_id}/fs:list`：
  - 请求：`{ "path": ".", "show_hidden": true, "allow_ignored_globs": [".tmp", ".tmp/**"], "allow_external_symlinks": true }`
  - 响应：`{ "code": 0, "msg": "success", "data": { "items": [{ "path": "...", "name": "...", "kind": "directory|file", "modified_at": "...", "etag": "..." }], "truncated": false } }`
- `GET /api/v1/oauth/usage`：
  - 响应：`{ "code": 0, "msg": "success", "data": { "kind": "ok", "quota": { "usages": { "limit5h": { "usedRatio": 0.08, "resetAt": "..." }, "limit7d": { "usedRatio": 0.0004, "resetAt": "..." } }, "extraUsage": null } } }`
