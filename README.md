# 月引（Moontide）

面向 Kimi Code 远程控制（`kimi rc`）的 HarmonyOS 原生多形态移动控制客户端（ArkTS + ArkUI 状态管理 V2 + HDS 光感材质）。

> **独立第三方声明**：月引（包名 `com.moontide.remote`）是由个人开发者独立开发的第三方开源 HarmonyOS 客户端，用于连接用户自己电脑上运行的 Kimi Code 远程服务（`code-rc.kimi.com` / `code-rc.kimi.ai` 或局域网直连）。本项目与 Kimi、月之暗面（Moonshot AI）无隶属、授权或合作关系。

## 安装体验（华为应用市场邀请测试）

月引目前还在华为应用市场正式上架的路上（备案与审核流程推进中），有需要可以先使用下方的 **1000 人公开邀请测试链接 / 邀请码**提前安装体验：

- **邀请测试链接**：[点击加入月引邀请测试](https://appgallery.huawei.com/link/invite-test-wap?taskId=45a830b8b4e920887eb19e2597e18d9e&invitationCode=8krwkAk03p4)
- **直链地址**：`https://appgallery.huawei.com/link/invite-test-wap?taskId=45a830b8b4e920887eb19e2597e18d9e&invitationCode=8krwkAk03p4`
- **邀请码**：`8krwkAk03p4`（公开测试群组，上限 1000 人，有效期至 `2026-12-27`）

**安装步骤：**
1. 使用搭载 HarmonyOS 6.1 及以上（推荐 HarmonyOS 7.0）的华为手机、折叠屏或平板，在**系统浏览器**中打开上方链接（若在微信等应用内被拦截，请复制链接到系统浏览器打开）。
2. 按页面提示同意加入测试后，自动跳转华为应用市场 / AppTest 下载安装。
3. 首次打开无需配对电脑，可直接通过内置的「示例演示电脑」体验完整界面与交互；登录配对后即可连接自己的宿主机电脑。

> 当前源码仓库已更新至 **`v1.0.7`（Build `1000007`）**。若邀请测试通道刚分发上一测试版，待 `v1.0.7` 上传邀请测试通过后，已加入测试群组的用户将通过华为应用市场 / AppTest 自动收到更新提示。

## 核心特性

- **多形态 HarmonyOS 原生适配**：覆盖折叠屏外屏（`326×326 vp` 极简盯盘审批）、直板机 / 折叠屏单栏（无底栏对话优先 + `HdsSideBar` 侧滑抽屉 + `bindSheet` 工作区）、大折叠展开双栏与鸿蒙平板三栏工作台；支持折叠屏折展往返保留阅读滚动位置、系统跟随的月之亮面 / 月之暗面主题与四档分级全局字号缩放。
- **完整公网远程控制链路**：原生 OAuth 授权登录与扫码配对、多电脑设备大厅与 SSH 代理主机切换、套餐 5h / 7d 额度与本地化重置时间展示、流式对话与思维链/工具轨迹折叠、会话隔离队列/插队（Steer）、单条撤回（`/undo`）、会话评分与一键权限审批。
- **触屏重构的交互体验**：
  - 底部极简浮卡输入框，输入 `/` 唤起轻量 Skills 联想浮层（支持 50+ Skills 过滤、高亮与最近使用置顶），点击 `+` 呼出分级点选面板（电脑文件浏览器、手机原生相册/文件上传、模型与思考强度、权限档位与 `Plan / Goal / Swarm / Tower` 模式）。
  - 精简三页签工作区（`任务` / `文件` / `改动`，支持多格式文件预览与离线 Mermaid 渲染回退）与居中悬浮「侧边提问」（`:btw` 协议，关闭收起暂存、后台续流状态圆点指示与一键「新建提问」）。
- **HarmonyOS 原生能力**：`AssetStoreKit` 加密凭证存储、智感握姿自适应按钮侧边、分级触感反馈、系统通知直批与后台多会话突发聚合通知，以及鸿蒙实况窗（`LiveViewKit`）。
- **内置演示模式**：无需配对即可在本地「示例演示电脑」中完整体验对话、审批、工作区与设置交互。

## 使用前提

1. 一台已安装并登录 Kimi Code（含远程控制权限）的 Mac / Windows / Linux 电脑，且保持开机联网不休眠。
2. 在电脑终端运行 `kimi rc`（或在 Kimi Code Desktop 中开启远程控制）。
3. 搭载 HarmonyOS 6.1（API 23）及以上系统的手机、折叠屏或平板（针对 HarmonyOS 7.0 API 26 启用原生沉浸光感材质，API 23 自动平滑降级）。

所有 Shell 执行、Git 操作、编译与文件读写均在你的远端宿主机电脑上完成，手机端只作为远程控制界面，不在本地运行代码执行环境。

## 从源码构建

### 环境要求

- **DevEco Studio 26.0.0**（HarmonyOS 7.0 API 26 SDK，兼容 `compatibleSdkVersion: 6.1.0(23)`）
- **Node.js 22+**（用于运行单元测试）

### 调试构建与运行

```bash
git clone https://github.com/wssz527/moontide.git
cd moontide
ohpm install --all
```

在 DevEco Studio 中打开工程根目录：

- **模拟器运行**：直接选择 HarmonyOS API 26 模拟器运行。
- **真机 / Release 签名**：仓库内的 `build-profile.json5` 始终保持 `"signingConfigs": []` 不提交任何个人签名信息。在 DevEco Studio 的 `File → Project Structure → Signing Configs` 配置你自己的签名后直接构建；如需保持仓库 `build-profile.json5` 干净，也可将加密后的 `signingConfigs` 放到仓库外的 `~/.ohos/moontide-signing/hvigor-signing-configs.json`，根目录 [`hvigorfile.ts`](hvigorfile.ts) 会在构建时自动注入。

命令行构建示例：

```bash
export DEVECO_SDK_HOME="/Applications/DevEco-Studio.app/Contents/sdk"
export JAVA_HOME="/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home"

# Debug HAP
hvigorw --mode module -p product=default -p buildMode=debug assembleHap --no-daemon

# Release APP（需先配置签名）
hvigorw --mode project -p product=default -p buildMode=release assembleApp --no-daemon
```

### 运行单元测试

项目包含 13 套 Node 单元测试（共 466 项用例），覆盖协议编解码、OpenAPI/AsyncAPI 契约模糊测试、流式解析与行更新不变量、状态机、队列与滚动快照、侧聊保活、工作区回归、Skills 联想、侧栏分页、设置模型、通知与折展监听：

```bash
export DEVECO_SDK_HOME="/Applications/DevEco-Studio.app/Contents/sdk"

node --test \
  commons/core_network/tests/mock-seed-data.test.mjs \
  commons/core_network/tests/openapi-asyncapi-fuzz.test.mjs \
  commons/core_network/tests/p1-contracts.test.mjs \
  commons/core_network/tests/remote-requests.test.mjs \
  features/feat_chat/tests/chat-remote-ux.test.cjs \
  features/feat_chat/tests/chat-text-protocol.test.cjs \
  features/feat_chat/tests/invariants-and-perf.test.cjs \
  features/feat_chat/tests/u1-slash-and-sidechat.test.cjs \
  features/feat_devices/tests/u2-sidebar-pagination.test.mjs \
  features/feat_settings/tests/u2-settings-models.test.mjs \
  features/feat_workspace/tests/workbench-regressions.test.cjs \
  products/default/tests/notification-state-invariants.test.cjs \
  products/default/tests/remote-notifications.test.cjs
```

## 工程结构

采用「1 个 Entry HAP + 7 个静态共享包 HAR」单向分层架构（`products/default` → `features/*` → `commons/*`）：

```text
├── AppScope/                # 应用包名、图标与版本号
├── commons/
│   ├── core_design/         # 语义色令牌、分级字号缩放、QuotaUsageCard、MaterialGate、断点与触感
│   ├── core_network/        # IRemoteDataSource、Live/Mock 数据源、RcpClient、RcSocketEngine 与协议模型
│   └── core_storage/        # AssetStoreKit 凭证库、Preferences、AppEndpoints 与法律条款文本
├── features/
│   ├── feat_devices/        # 侧栏会话管理、设备大厅、OAuth 登录与扫码配对
│   ├── feat_chat/           # 流式对话、工具轨迹、审批条、极简浮卡输入框与 / Skills 联想
│   ├── feat_workspace/      # 三页签工作区（任务 / 文件 / 改动）与侧边提问悬浮窗
│   └── feat_settings/       # 设置中心（外观与阅读、对话习惯、账号额度、智能体、MCP 开关、SSH、关于与反馈）
├── products/default/        # EntryAbility、通知/实况窗协调器与多形态自适应壳层
└── DOCS/                    # Kimi Code 远程控制协议测绘文档（PROTOCOL.md 与 API 样本）
```

详细架构准则与协议规范见 [`AGENTS.md`](AGENTS.md) 与 [`DOCS/PROTOCOL.md`](DOCS/PROTOCOL.md)。

## 隐私与安全

- 开发者不运营任何中转或存储用户对话的服务器；网络通信仅在你同意隐私政策并主动登录后，发往你所选的 Kimi Code 远程服务或你自己的直连宿主机。
- 登录凭证通过 HarmonyOS `AssetStoreKit` / 系统密钥库在本机加密保存；应用不含广告或第三方统计 SDK。
- 在线隐私政策与用户协议见 [月引隐私政策与用户协议](https://wssz527.github.io/moontide-legal/)，问题反馈与建议请提交 [GitHub Issues](https://github.com/wssz527/moontide/issues)。

## 许可证

本项目采用 [MIT License](LICENSE) 开源。
