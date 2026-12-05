<div align="center">

<img src="DOCS/images/icon.png" alt="月引 Moontide 图标" width="96" />

# 月引（Moontide）

**HarmonyOS 原生多形态 Kimi Code 远程控制客户端**

随时随地用华为手机、折叠屏或鸿蒙平板，远程盯盘电脑上的 AI 编程任务、一键审批命令、查看代码改动

[![Latest Release](https://img.shields.io/github/v/release/wssz527/moontide?label=Release&color=1a88ff)](https://github.com/wssz527/moontide/releases/latest)
[![Platform](https://img.shields.io/badge/HarmonyOS-6.1%20%E2%80%94%207.0-0a59f7)](#使用前提)
[![License: MIT](https://img.shields.io/github/license/wssz527/moontide?color=2ea043)](LICENSE)
[![邀请测试](https://img.shields.io/badge/%E5%8D%8E%E4%B8%BA%E5%BA%94%E7%94%A8%E5%B8%82%E5%9C%BA-%E5%85%AC%E5%BC%80%E9%82%80%E8%AF%B7%E6%B5%8B%E8%AF%95-00a870)](#立即体验华为应用市场公开邀请测试)

独立第三方开源客户端 · 内置免配对演示模式 · 无广告无统计 SDK · 零中转服务器 · MIT 开源

[立即体验](#立即体验华为应用市场公开邀请测试) · [效果预览](#效果预览) · [核心能力](#核心能力) · [使用前提](#使用前提) · [源码构建与测试](#从源码构建与测试)

</div>

> **独立第三方声明**：月引（包名 `com.moontide.remote`）是由个人开发者独立开发的第三方开源 HarmonyOS 客户端，用于连接用户自己电脑上运行的 Kimi Code 远程服务（`code-rc.kimi.com` / `code-rc.kimi.ai` 或局域网直连）。本项目与 Kimi、月之暗面（Moonshot AI）无隶属、授权或合作关系。

---

## 立即体验（华为应用市场公开邀请测试）

月引目前正在推进华为应用市场正式上架（备案与审核流程中）。想提前尝鲜，可直接通过下方的 **1000 人公开邀请测试通道** 安装：

- **邀请测试入口**：[点击加入月引邀请测试](https://appgallery.huawei.com/link/invite-test-wap?taskId=45a830b8b4e920887eb19e2597e18d9e&invitationCode=8krwkAk03p4)
- **邀请码**：`8krwkAk03p4`（公开测试群组，上限 1000 人，有效期至 `2026-12-27`）
- **直链复制**：`https://appgallery.huawei.com/link/invite-test-wap?taskId=45a830b8b4e920887eb19e2597e18d9e&invitationCode=8krwkAk03p4`

**三步上手：**
1. 在搭载 HarmonyOS 6.1 及以上（推荐 HarmonyOS 7.0）的华为手机、折叠屏或平板上，用**系统浏览器**打开上方链接（若在微信等应用内打不开，复制到系统浏览器即可）。
2. 按提示同意加入测试后，自动跳转华为应用市场 / AppTest 下载安装。
3. 首次打开**无需先配对电脑**，可直接进入内置的「示例演示电脑」体验完整对话、审批与工作区交互；登录扫码后即可控制自己的宿主机电脑。

> 当前源码仓库已更新至 **`v1.0.7`（Build `1000007`）**。待该版本邀请测试审核通过后，已加入测试群组的用户将通过华为应用市场 / AppTest 自动收到更新提示。

---

## 效果预览

<p align="center">
  <img src="DOCS/images/unfolded-workbench.jpg" alt="月引大折叠展开双栏工作台（月之暗面）" width="100%" />
  <br />
  <sub><strong>大折叠 / 鸿蒙平板双栏工作台</strong>：左侧查看流式对话、工具轨迹与 Goal / Tower 进度，右侧三页签工作区实时追踪任务清单与后台子代理输出</sub>
</p>

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="DOCS/images/phone-sidebar.jpg" alt="月引单栏侧滑抽屉与套餐额度卡" width="88%" />
      <br />
      <sub><strong>原生侧滑抽屉与额度看板</strong>：多电脑与 SSH 代理设备大厅一键切换，底部实时展示 5h / 7d 套餐额度</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <img src="DOCS/images/phone-skills-slash.jpg" alt="月引单手触屏与斜杠 Skills 联想浮层" width="88%" />
      <br />
      <sub><strong>为触屏重构的输入体验</strong>：输入 <code>/</code> 呼出轻量 Skills 联想浮层，单手也能流畅下达远端编程指令</sub>
    </td>
  </tr>
</table>

---

## 核心能力

- **全形态鸿蒙原生布局**：
  - **折叠屏外屏（`326×326 vp`）**：极简任务盯盘与单屏大按钮快捷审批。
  - **直板机 / 折叠单栏**：无底栏对话优先布局 + 原生 `HdsSideBar` 边缘侧滑抽屉 + `bindSheet` 三页签工作区。
  - **大折叠展开双栏 / 鸿蒙平板三栏**：边看对话流边盯任务与代码 Diff，折展切换自动保留阅读滚动位置；支持跟随系统的「月之亮面 / 月之暗面」主题与四档全局字号缩放。
- **完整公网远程控制链路**：原生 OAuth 登录与扫码配对、多电脑与 SSH 代理主机切换、套餐 5h / 7d 额度与本地化重置时间展示、流式对话与思维链/工具轨迹折叠、运行中消息排队与插队（Steer）、单条撤回（`/undo`）、会话评分与一键权限审批。
- **专为手机触屏重构的交互**：
  - 极简浮卡输入框：输入 `/` 联想 50+ Skills（支持搜索高亮与最近使用置顶）；点击 `+` 呼出分级点选面板，单手浏览电脑文件引用、上传手机相册/文件、切换模型、思考深度、权限档位与 `Plan / Goal / Swarm / Tower` 模式。
  - 精简三页签工作区（`任务` / `文件` / `改动`，支持多格式预览与离线 Mermaid 渲染回退）+ 居中悬浮「侧边提问」（`:btw` 协议，收起暂存、后台续流状态指示）。
- **鸿蒙系统级体验**：`AssetStoreKit` 加密凭证保管、**智感握姿**自适应按钮侧边、分级物理触感反馈、系统通知直批、后台多会话突发聚合通知与实况窗（`LiveViewKit`）。
- **免配对内置演示模式**：打开就能在「示例演示电脑」里完整体验全部交互，先看手感再连电脑。

---

## 使用前提

1. 一台已安装并登录 Kimi Code（含远程控制权限）的 Mac / Windows / Linux 电脑，保持开机联网不休眠。
2. 在电脑终端运行 `kimi rc`（或在 Kimi Code Desktop 中开启远程控制）。
3. 搭载 HarmonyOS 6.1（API 23）及以上系统的华为手机、折叠屏或平板（HarmonyOS 7.0 API 26 启用原生 HDS 光感材质，API 23 自动平滑降级）。

> 所有 Shell 执行、Git 操作、编译与文件读写均在你的远端宿主机电脑上完成，手机端仅作为远程控制界面，不在手机本地运行代码执行环境。

---

## 隐私与安全

- **零中转服务器**：开发者不运营任何中转或存储用户对话的服务器；网络通信仅在你同意隐私政策并主动登录后，直连你所选的 Kimi Code 远程服务或你自己的宿主机。
- **本机硬件级加密保管**：登录凭证通过 HarmonyOS `AssetStoreKit` / 系统密钥库在本机加密保存；应用不含任何广告或第三方统计 SDK。
- **公开合规文档**：在线查阅 [月引隐私政策与用户协议](https://wssz527.github.io/moontide-legal/)，问题反馈与建议欢迎提交 [GitHub Issues](https://github.com/wssz527/moontide/issues)。

---

## 从源码构建与测试

<details>
<summary><strong>开发环境要求与 HAP / APP 构建命令</strong>（DevEco Studio 26.0.0 / HarmonyOS 7.0 API 26 / Node.js 22+）</summary>

```bash
git clone https://github.com/wssz527/moontide.git
cd moontide
ohpm install --all
```

在 DevEco Studio 中打开工程根目录：

- **模拟器运行**：直接选择 HarmonyOS API 26 模拟器运行。
- **真机 / Release 签名**：仓库内 `build-profile.json5` 始终保持 `"signingConfigs": []`，不提交任何个人签名信息。可在 DevEco Studio 的 `File → Project Structure → Signing Configs` 配置自己的签名，或把加密后的 `signingConfigs` 放到仓库外 `~/.ohos/moontide-signing/hvigor-signing-configs.json`，根目录 [`hvigorfile.ts`](hvigorfile.ts) 会在构建时自动注入。

命令行构建：

```bash
export DEVECO_SDK_HOME="/Applications/DevEco-Studio.app/Contents/sdk"
export JAVA_HOME="/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home"

# Debug HAP
hvigorw --mode module -p product=default -p buildMode=debug assembleHap --no-daemon

# Release APP（需先配置签名）
hvigorw --mode project -p product=default -p buildMode=release assembleApp --no-daemon
```

</details>

<details>
<summary><strong>运行 13 套单元测试</strong>（共 466 项用例）</summary>

覆盖协议编解码、OpenAPI/AsyncAPI 契约模糊测试、流式解析与增量行更新、状态机、队列与滚动快照、侧聊保活、工作区回归、Skills 联想、侧栏分页、设置模型、通知与折展监听：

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

</details>

<details>
<summary><strong>工程结构</strong>（1 Entry HAP + 7 HAR 单向分层架构）</summary>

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

</details>

---

## 许可证

本项目采用 [MIT License](LICENSE) 开源。
