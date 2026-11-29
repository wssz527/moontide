# DOCS/samples 协议采集样本说明

本目录已完整采集 Phase 1（Session 01）编写 `DOCS/PROTOCOL.md` 与 `IRemoteDataSource.ets` 所需的全部权威协议样本与实测抓包结论。

> **安全提示**：仓库 `.gitignore` 已忽略 `*.har` 与 `DOCS/samples/raw-captures/` 目录，防止将原始会话抓取数据或敏感字段提交至 Git。本目录下所有已跟踪文件均已审计确认不含本机路径、真实设备 ID、用户 ID、Cookie 或 Token。

---

## 已采集样本清单（全部就绪）

| 文件 | 来源与版本 | 用途与重点 |
| :--- | :--- | :--- |
| `desktop-openapi.json` | 实测在线 `kimi-code-desktop/1.4.2`（Server **`2.7.2`**）`GET /openapi.json` | **Phase 1 主基线（REST）**：完整 **101 条**最新单机 REST 路由（含 SSH `/api/v1/hosts*`、`/api/v1/sessions/{id}/agents/{agent_id}/turns`、`:btw` 侧边提问、`fs:pull_request`、新版 `/api/v1/mcp/*` 等） |
| `desktop-asyncapi.json` | 实测在线 `kimi-code-desktop/1.4.2`（Server **`2.7.2`**）`GET /asyncapi.json` | **Phase 1 主基线（WebSocket）**：完整 **28 种**新版 WS 帧（`turns` / `turn` / `item` / `item_delta` / `agent` / `context` / `goal` / `todo` / `task_watch` / `task_output` / `interaction` / `notice` / `response`） |
| `code-rc-live-capture-summary.md` | 实测公网 `https://code-rc.kimi.com/` 及在线设备抓包汇总（脱敏） | **中转平台层 + 实测差异与能力边界**：`code-rc-session` HttpOnly Cookie 规则、`/auth/*` 与 `/v1/remote/devices*` 平台接口、公网无 subprotocol WS 握手规则、Desktop `2.7.2` vs CLI `2.4.1` 差异、以及内置浏览器/交互 PTY 终端仅走 Electron `window.kimiDesktop` IPC 的代码级确证 |
| `openapi.json` | 本地 `kimi` CLI `2.4.1` `GET /openapi.json` | 历史/CLI 兼容对照（106 条路径，OpenAPI 3.0.3） |
| `asyncapi.json` | 本地 `kimi` CLI `2.4.1` `GET /asyncapi.json` | 历史/CLI 兼容对照（19 种旧版 WS 帧，AsyncAPI 3.1.0） |
| `server-api-official.md` | 官方文档 [Server API](https://www.kimi.com/code/docs/en/kimi-code-cli/reference/server-api.html) | 人类可读协议说明、信封规范、错误码分段与二进制 Range/ETag 下载语义 |

官方文档参考：
- [Local Server and API](https://www.kimi.com/code/docs/en/kimi-code-cli/guides/server.html)
- [远程控制（CLI）](https://www.kimi.com/code/docs/kimi-code-cli/guides/remote-control.html)
- [远程控制（Desktop）](https://www.kimi.com/code/docs/kimi-code-desktop/remote-control.html)
