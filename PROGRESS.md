# PROGRESS.md — kimi-code-harmony 项目动态进度锚点

> 本文件与根目录 `AGENTS.md` 共同构成跨会话双文件锚点。任何研发会话开始前须先读取本文件，每完成一个阶段或与用户沟通敲定新设计变更后须同步更新。

---

## 1. 当前状态

- **当前所处阶段**为 **`1.0.7 (1000007)` 已完成干净 Release 双包签名与验签（全仓 13 套 Node 测试 466/466 通过、`Pura X Max` + `Mate X7` 双机实测 0 崩溃、GLM-5.3 Flash 独立终审收口），已同步公开 GitHub（`main` + `v1.0.7` 标签与 Release）并提交华为 AGC 邀请测试（预审中 / 上架自检中，发送测试通知 = 否，测试期 `2026-12-05 19:15:03 ~ 2027-02-28 23:59:59`）**。本版本合并了 `1.0.6` r6/r7 的远程审批与协议加固、r7+ 的 Goal 空续跑队列修复、全仓 11.6x–72.4x 热路径性能优化与净减 2,078 行代码精简、3 套契约/状态机模糊测试以及第二轮 5+2 项真机体验收口。
- **最新更新时间**为 2026-12-05。
- **`1.0.7 (1000007)` 完整变更明细（基于 `v1.0.6` r5 公开基线累计）**：
  - **远程审批与协议加固（原 r6/r7）**：修复 REST `GET /interactions` 缺 `status` 默认按 `'pending'` 解码、区分业务 `40401` 与裸路由 HTTP `404` -> `CAPABILITY_UNSUPPORTED`、移除 `RemoteNotificationCoordinator.readPendingInteractions()` 绕过 `interactionRevision` 的空快照误清；同步落地 5 项同类协议加固（`task.list` 混合条目容错、完整 v2.7 `session` 省略 `pending_interaction` 清除侧栏旧角标、`listPrompts` 三态 404 兼容、会话查询多值参数对齐 OpenAPI、交互毫秒时间戳转 ISO、WS 提问结束帧 `string | true` 答案兼容）与最小必填字段契约单测。
  - **历史缺陷修复（r7+）**：修复 `Kimi Code.app` v1.5.1 `GET /sessions/{id}/prompts` 导出空内容内部续跑项（`goal_continuation` / `retry` 等 `content: []`）导致排队条误显示「（仅包含附件）」，以及 `Goal 目标续跑` 渲染空灰用户气泡和无意义 `···` 菜单的问题——`ChatComposerModels` / `ChatStreamController` / `LocalPromptQueueStore` 过滤无效内部排队项（保留 `queueIdleConfirmed` 空闲门禁），`ChatRowModels` / `UserMessageCard` 将无正文 `goal` 续跑项渲染为居中轻量胶囊。
  - **全仓 10x+ 热路径性能优化、代码精简与不变量/契约加固（2026-12-05）**：在完整保留上述全部 r7+ 修复前提下完成 5 波重构与验证：
    1. **核心热路径提速 11.6x – 72.4x**（`work/refactor-perf/bench.cjs` 同机前后对照）：12.5 KB Markdown 300 帧增量流式解析 `62.02 ms → 4.78 ms`（**13.0x**，块 key 抖动 `320 → 24`）；200 轮对话 100 次单轮增量行更新 `97.76 ms → 1.35 ms`（**72.4x**）；300 帧工具 `input_text` 流式 + O(1) `TransitionOwnerTracker`（消除未闭合 JSON `JSON.parse` 异常风暴）`5.82 ms → 0.29 ms`（**20.1x**）；`JsonCodec.getRaw` 30 万次查询 `68.56 ms → 5.90 ms`（**11.6x**）；主对话（`ChatStagePanel`）与侧栏（`DevicesSidebarPanel`）启用 `Repeat.virtualScroll({ reusable: false })`。
    2. **代码精简与跨模块单源收敛**：裁剪 `IRemoteDataSource` 42 个 UI 零调用桌面遗留方法及传递死代码（`160 → 118`，`core_network` 净减 `2,066` 行）并引入 `RemoteReadCoordinator` 单飞去重覆盖 7 个高频读取接口；合并 `PhoneSingleShell`/`SplitBenchShell` 重复（10 行重复窗口 `109 → 7`，打破横向依赖，抽取 `ShellRuntime`/`ShellChrome`/`ShellOverlays`/`ShellSessionActions`/`SideChatMarkdownHost`）；合并 `feat_settings` 子页与路由重复（净减 `700` 行，重复窗口 `63 → 14`，修复 `SessionMaintenanceSubpage` 无参 `captureRemoteSource` 误重载）；上移公共 `DomainLabels` / `SandboxMarkup` / `ContextImageLoader`，跨模块重复导出清零（`6 → 0`），全仓跨文件 10 行重复窗口 `224 → 45`（-79.9%），业务 `.ets` 总行数 `102,834 → 100,756`（净减 `2,078` 行），`@Monitor` `149 → 120`、`@Computed` `0 → 69`。
    3. **缺陷防治与全量自动化验证**：修复 `EntryAbility` 冷启动 `notificationCoordinator.start()` 与会话恢复竞态、`OuterMiniShell` 问题快照 `questionRevision` 防复活、`JsonCodec` 数值 `Number.isFinite` 拦截 `Infinity`/`-Infinity`；新增 3 套自动化测试（`commons/core_network/tests/openapi-asyncapi-fuzz.test.mjs` 覆盖 OpenAPI 101 路径与 AsyncAPI 28 消息 × 8 对抗变体、`features/feat_chat/tests/invariants-and-perf.test.cjs` 含逐字符 Markdown 对拍/500 步转场对拍/万步排队状态机不变量、`products/default/tests/notification-state-invariants.test.cjs` 万步通知状态机不变量）。
    4. **全仓单测与模拟器全链路实测验收（2026-12-05）**：
       - **自动化验收**：全仓 13 套 Node 测试 **462/462 通过**；HarmonyOS 7 API 26 全仓 8 模块签名 Debug HAP（`assembleHap --no-daemon`）`BUILD SUCCESSFUL`（0 ArkTS Error）；**GLM-5.3 Flash 独立代码审查** 0 Critical / 0 High / 0 Medium，已顺手根治其指出的 Low-1（`TransitionOwnerTracker.updateRow` 路径碰撞时保持最后一行所有权）并补回归测试。
       - **`Pura X Max`（HarmonyOS 7.0 API 26）双形态实测与真机问题闭环**：覆盖折叠窄屏浅/深色（`PhoneSingleShell`）、展开双栏浅/深色（`SplitBenchShell`）、折展滚位保持、`HdsSideBar` 与底部 `QuotaUsageCard`、设置中心全部子页及展开居中模态窗、`+` 面板与电脑文件选择、3 页签工作区、`:btw` 居中悬浮窗，以及 Demo 模式下流式输出/排队自动出队/普通审批/高危拦截/结构化多选提问/504 休眠唤醒；实测全流程 `hilog`（`work/refactor-sim-verify/hilog-app.txt`、`full-app-hilog.txt`）**0 JS 崩溃、0 未捕获异常、0 `Material inactive: out of scope` 告警**。
       - **真机实测顺手根治**：在 664vp 展开横屏弹出软键盘并输入 `/` 时，发现「被动状态条 + 固定高度 Slash 列表 + 底部安全区」合计超出键盘后可用高度把输入卡挤出屏外（窄屏也会把被动状态条顶进状态栏）；已在 `ChatSlashSkillModels` / `ChatStagePanel` / `ComposerCapsule` 落地基于实测容器高度 `stageHeightVp` 的动态高度预算与软键盘压缩自适应收敛，补回归单测并重编安装 HAP 在展开/折叠双形态截屏复测通过（`work/refactor-sim-verify/35-demo-slash-fixed.jpeg`、`38a-folded-dark-slash-fixed.jpeg`），实测完成后模拟器已还原至原始在线状态（月之亮面 + 公网中转，关闭示例演示模式与调试浮窗）。
       - **GLM-5.3 Flash 独立视觉与日志复核（首轮）**：独立逐张审查 21 张实拍截图、两份 `hilog` 日志与本次 4 文件修复 diff，结论 **0 Critical / 0 High / 0 Medium**（仅记录 2 条非阻塞 Low 说明：仅开发者选项开启的 Demo `6 场景调试` 悬浮胶囊与工作区 `改动` 页签右端轻微叠压；常规直板机弹键盘同样命中底部安全区收敛属预期行为）。
    5. **第二轮深度缺陷清扫、跨设备双形态复测与 GLM 终审收口（2026-12-05）**：
       - **5 项体验/边界问题根治 + 2 项终审细节收口**：① `MockSeedData.ets` 全面改为相对 `Date.now()` 动态时间戳（任务耗时不再漂移至 `268h+`，审批/提问 `expiresAt` 固定未来 10 分钟内）并补时钟推进回归单测；② `ChatSlashSkillModels` / `ApprovalDock` / `ChatStagePanel` / `ComposerCapsule` 补齐短视口软键盘下 `ApprovalDock`（含补充意见、结构化提问、Plan）与 `+`/运行参数面板高度动态收敛（`computeApprovalDockMaxHeight` / `computeComposerSheetMaxHeight`）；③ `DebugScenarioOverlay` 引入 `floating` / `inline_trigger` / `panel_only` 三模式——`SplitBenchShell` 触发器内联进顶栏且展开面板按 `workspacePanelVisible` 自动下移至工作区页签行下方（顶缘 `y≈415px` vs 页签底缘 `y≈372px`，0px 叠压）并置于设置模态与 `:btw` 下层，`PhoneSingleShell` 移入 `renderChatContent()` 内部并在打开侧栏/工作区/侧聊时隐藏，`AdaptiveRootShell` 仅保留 `outer_mini` 顶层入口；④ `DeveloperOptionsSubpage` 将 `SettingsNoticeBanner` 下移至「调试开关」卡片下方并固定常驻说明文案，切换「示例演示模式」时卡片内全部行 **0px 位移**；⑤ `OuterMiniShell` 补齐 504 探活中/失败提示、`wakeProbeSeq` 防迟到回包串线与离页清理。
       - **全仓单测、构建与双机实测**：全仓 Node 测试增至 **466/466 通过**（0 失败），签名 Debug HAP（`assembleHap --no-daemon`）`BUILD SUCCESSFUL`（0 Error / 0 新增警告），静态红线全过（0 横向依赖、0 V1 装饰器、0 同节点 `.bindContentCover`+`.bindSheet`、空 `signingConfigs`）。在 **`Pura X Max`**（API 26，折 `1264×1848` / 展 `2584×1828`，产物 `work/refactor-sim-verify/round2/`）与 **`Mate X7`**（API 26，折 `1080×2444` / 展 `2210×2416`，产物 `work/refactor-sim-verify/matex7/`）完成跨设备实测：双机实拍验证 664vp 审批补充意见/提问软键盘、`346×782vp` 折叠 `/` 浮层、新鲜相对时间、开发者选项 0px 位移、宽屏展开调试台零叠压与模态层级，全流程 `hilog` **0 JS 崩溃、0 未捕获异常、0 `Material inactive: out of scope`、0 路由错误**，两台模拟器均已还原至原始在线状态并优雅停止。
       - **GLM-5.3 Flash 独立终审与闭环**：独立审查 13 个改动文件、双机 `hilog` 与 15 张实拍图，核实出的 1 项 Medium（宽屏展开态调试台叠压工作区页签）与 1 项 Low（切换演示模式时「模拟握姿」微位移）均已当场修复、重跑 466/466 单测、重编 HAP 并在 `Pura X Max` 实拍闭环（`46-unfolded-debug-panel-no-overlap.jpeg`、`47-dev-zero-shift.jpeg`）；未覆盖环境：`MatePad Pro 13` 缺本机 `tablet_arm` 镜像、`Mate 90 Pro` 模拟器实例自身系统 BMS `router_map_V2` SQLite page 850 损坏（未擅自擦除重置）。
- **工程路径**为仓库根目录（见 `README.md` 构建说明）。
- **Git 状态（开源仓库同步）**：基于 `1.0.4` 的 `c0e3616` 完成 `1.0.5` 开源归档（`2286567`，标签 `v1.0.5`），完整本地研发历史保留于本地分支 `archive/local-dev-history`；公开 `main` 已同步至 `v1.0.7`（`1000007`）并推送标签与 GitHub Release。本机加密签名配置继续隔离在 `~/.ohos/moontide-signing/hvigor-signing-configs.json`（不入库）。
- **发布记录**：
  - **`1.0.7 (1000007)` 正式签名候选包（当前 AGC 邀请测试预审版）**：干净 `hvigorw clean` + `assembleApp`（`buildMode=release`，98 任务 0 错误，`work/v107-verify/final-release-build.log`）产出，已冻结归档至 `work/v107-sign/`（`build-profile.json5` 保持 `"signingConfigs": []`）并已上传提交华为 AGC 邀请测试（使用场景「测试和正式上架」，合法性检测「已达标」，群组 `Kimi Code 社群邀请测试` + `公开`，**发送测试通知 = 否**，上架自检已开启并处于「自检中」，测试时间 `2026-12-05 19:15:03 ~ 2027-02-28 23:59:59`，分享链接 `https://appgallery.huawei.com/link/invite-test-wap?taskId=738d40bab8995c6ec8cd89a92a89f744`）：
    - 外层上架 `.app`：`work/v107-sign/moontide-1.0.7-signed.app`（`2,222,065 bytes`，SHA-256 `f9dfc1b54f9157fb4dcbe9a8620cad95e57589b6fae447d96e068b806815ddf9`），`unzip -tq` 与 `hap-sign-tool.jar verify-app` 通过（v3 签名块 2 个 / Release 证书 `2026-11-26 ~ 2029-11-26` / `Digest verify result: true` SHA-256 / `verify-app success`，日志 `work/v107-verify/verify-app.log`），`pack.info` 确认为 `com.moontide.remote`、`1.0.7 / 1000007`、`0 sourceMaps`。
    - 同批独立已签 Release `.hap`：`work/v107-sign/moontide-1.0.7-signed.hap`（`5,108,306 bytes`，SHA-256 `dd5517378c37031ba3251a4753a7c4e379888a33efe22d154132ae1cc7a2f0ab`），`unzip -tq` 与 `verify-app` 通过（v3 签名块 3 个 / `profile type is: release` / 代码与权限签名通过 / `verify-app success`，日志 `work/v107-verify/verify-hap.log`）；`module.json` 确认为 `com.moontide.remote`、`1.0.7 / 1000007`、`debug=false`、`buildMode=release`、`minAPIVersion=60100023`、`targetAPIVersion=260000026`、`ohos.arkui.UIMaterial.state=enable`、`0 sourceMaps`，内含 `resources/rawfile/live_capsule_icon.png`（`8,225 bytes`）与全套 5 项分层/启动 PNG 资源（与 r7 逐文件哈希一致）；全仓 13 套 Node 测试 **466/466 通过**，`Pura X Max` + `Mate X7` 双机实测 0 崩溃，GLM-5.3 Flash 独立终审收口。
  - **`1.0.6 (1000006)` 历史归档（原 AGC 邀请测试版，r7）**：干净 `hvigorw clean` + `assembleApp`（`buildMode=release`，0 错误）产出，已冻结归档至 `work/v106-sign/` 并替换原 r5 重新提交 AGC 邀请测试（群组 `Kimi Code 社群邀请测试` + `公开`，**发送测试通知 = 否**，分享链接 `https://appgallery.huawei.com/link/invite-test-wap?taskId=4501d1fe5d980ba5a857bd55d0c814a4`）：
    - 外层上架 `.app`：`work/v106-sign/moontide-1.0.6-r7-signed.app`（`2,154,861 bytes`，SHA-256 `42fd3064f0df1d81844c6b2f93518c8d99cc5ebba1193e5e66386fd78c0061f1`），`unzip -tq` 与 `hap-sign-tool.jar verify-app` 通过（v3 签名块 2 个 / `Digest verify result: true` SHA-256 / `verify-app success`），AGC 合法性检测「已达标」，已核对内含最新分层图标（与 r5/r6 哈希一致）。
    - 同批独立已签 Release `.hap`：`work/v106-sign/moontide-1.0.6-r7-signed.hap`（`4,822,164 bytes`，SHA-256 `015f2fdc396f668003657934aa0b966b103301e9109da2f23dbc7841548be2f7`），`unzip -tq` 与 `verify-app` 通过（v3 签名块 3 个 / Release Profile / 代码与权限签名通过 / `verify-app success`）；全仓 10 个 Node 测试文件 **438/438 通过**，GLM-5.3 Flash 独立审查 `CLEAN`。
  - **`1.0.6 (1000006)` 历史归档（r6 / r5）**：r6（`moontide-1.0.6-r6-signed.app` / `.hap`，417/417 通过，仅含审批修复）与 r5（`moontide-1.0.6-r5-signed.app` / `.hap`，413/413 通过，已撤销原 AGC 审核）均保留于 `work/v106-sign/` 未覆盖。
  - **`1.0.6 (1000006)` 历史归档（r5 详细基线）**：干净 `hvigorw clean` + `assembleApp`（`buildMode=release`，98 任务 0 错误，`work/v106-verify/final-release-build-r5.log`）产出，已冻结归档至 `work/v106-sign/`（`build-profile.json5` 保持 `"signingConfigs": []`）：
    - 外层上架 `.app`：`work/v106-sign/moontide-1.0.6-r5-signed.app`（`2,154,569 bytes`，SHA-256 `507541d6da251388662a8080d0e22ef0703fee9fc95acfad6690c38aa8dd9429`），`unzip -tq` 与 `hap-sign-tool.jar verify-app` 通过（`Digest verify result: true` SHA-256 / `verify-app success`，日志 `work/v106-verify/verify-app-r5.log`）。
    - 同批独立已签 Release `.hap`：`work/v106-sign/moontide-1.0.6-r5-signed.hap`（`4,819,626 bytes`，SHA-256 `117e5b62df39313d80b433be17d3e49507305e412cc7044a0d9490d1bc6e7b75`），`unzip -tq` 与 `verify-app` 通过（Release Profile / 代码与权限签名通过 / `verify-app success`，日志 `work/v106-verify/verify-hap-r5.log`）；`pack.info` / `module.json` 确认 `com.moontide.remote`、`1.0.6 / 1000006`、`debug=false`、`minAPIVersion=60100023`、`targetAPIVersion=260000026`、`ohos.arkui.UIMaterial.state=enable`、`0 sourceMaps`，内含 `resources/rawfile/live_capsule_icon.png`（`8,225 bytes`）。
    - 经 GLM-5.3 Flash 独立代码与体验审查（`clean`，`work/v106-verify/review-glm-r5.md`）与双模拟器实测验证（Pura X Max `install-fold-r5.log` 10/10 折展滚位保持与 UI 全项实拍；Mate X7 `install-matex7-r5.log` 通知回跳覆盖旧阅读锚点、10 秒 4 会话突发聚合与实拍精修复测）；历史冻包（1.0.5 与 1.0.6 r1/r2/r3/r4）均完整保留。
  - **`1.0.6 (1000006)` 历史归档（r4）**：`work/v106-sign/moontide-1.0.6-r4-signed.app`（`2,133,844 bytes`，SHA-256 `a9b82384f38cd7158bf646fbe10c0000a1ad33a19b7057ad351eb8a619a869e3`）与 `moontide-1.0.6-r4-signed.hap`（`4,774,826 bytes`，SHA-256 `bfd0a274f9e1ba5518e9474e9b2c1d671f35c7caee9be03b5cff3ba961bb268d`），396/396 通过、DeepSeek 终审 `clean`，保留归档未覆盖。
  - **`1.0.5 (1000005)` 候选包（上一份冻结版）**：干净 `hvigorw clean` + `assembleApp`（`buildMode=release`，98 任务 0 错误）产出，并已冻结备份至 `work/v105-sign/`：
    - 外层上架 `.app`：`build/outputs/default/kimi-code-harmony-default-signed.app`（冻结归档：`work/v105-sign/moontide-1.0.5-signed.app`，`1,911,720 bytes`，SHA-256 `e0fadc37a76594d95f77d896d7e569f9626ee7bb0ff026bb800363bb3278b955`），`hap-sign-tool.jar verify-app` 通过（Signing Block v3 / block count 2 / SHA-256 `true` / Release 证书 `2026-11-26 ~ 2029-11-26`），`pack.info` 确认为 `com.moontide.remote`、`1.0.5 / 1000005`、兼容 API 23、目标 API 26、`releaseType=Release`，无 `sourceMaps.map`。
    - 同批独立已签 Release `.hap`：`products/default/build/default/outputs/default/default-default-signed.hap`（冻结归档：`work/v105-sign/moontide-1.0.5-signed.hap`，`4,493,525 bytes`，SHA-256 `2d835da7d59f0211ecef88be9c448c0bdb8ae0df7742d9f93d6cc1648c2d705c`），`verify-app` 通过（Signing Block v3 / block count 3 / `profile type is: release` / 代码与权限签名通过 / 同张 Release 证书），`module.json` 确认 `1.0.5 / 1000005`、`debug=false`、`buildMode=release`、`minAPIVersion=60100023`、`targetAPIVersion=260000026`、`ohos.arkui.UIMaterial.state=enable`，无 `sourceMaps.map`。
    - 说明：保持 `build-profile.json5` 原样（未开启 `packOptions.appWithSignedPkg`），沿用华为 `assembleApp` 标准形态——外层 `.app` 签名、包内嵌入的 `default-default.hap`（`4,423,189 bytes`，SHA-256 `b494e9a017d853f331c69616e3b2c3125b473d0c268986ddcdc5c91a02cd2628`，`module.json` 与独立 `.hap` 一致且无 `sourceMaps.map`）不含内嵌签名块（与 `1.0.4` 默认行为一致）。
  - **`1.0.4 (1000004)` 冻结归档**：提交 `c0e3616`（详见 §2.15），归档包保存在 `work/v104-sign/`（原 `.app` `1,919,789 bytes`，SHA-256 `7caf2f775e9060c5e8c57a6d92591a8a0d32731dda2f94511fed91e674358da5`；原 `.hap` `4,564,540 bytes`，SHA-256 `fcd4fe06131147e6d8c773c5b98335d5876fb590a61ab70ec292dad550ad9a00`），本轮未触碰。上一份历史双签构建为 `1.0.3`（见 §2.14）。

---

## 2. 已完成环境与文件清单

### 2.1 HarmonyOS 7.0（API 26）编译与调试环境基线
- **IDE**：DevEco Studio 26.0.0 Release（Build `26.0.0.865`，macOS ARM64）
- **SDK**：HarmonyOS 26.0.0（API 26 Release，`hms` + `openharmony`，通过 `DEVECO_SDK_HOME` 指定）
- **CLI 工具链**：`hvigorw`（6.26.9）、`ohpm`（26.0.0.630）、`hdc`（3.2.0f）
- **打包用内置 Java 运行时（JBR）**：CLI 执行 `PackageHap` / `assembleApp` 时需声明 `JAVA_HOME` 指向 DevEco Studio 内置 `jbr/Contents/Home`

### 2.2 Phase 0 核心锚点与协议样本清单

| 路径 | 说明 |
| :--- | :--- |
| `AGENTS.md` | 项目最高架构准则、五阶段流程、防漂移协作协议、8 模块分层、HarmonyOS 7 视觉与断点规范 |
| `PROGRESS.md` | 动态进度与设计变更检查点（本文件） |
| `.gitignore` | HarmonyOS / DevEco Studio 构建产物、中间目录 `work/` 及敏感抓包文件（`*.har`、`DOCS/samples/raw-captures/`）忽略规则 |
| `DOCS/samples/desktop-openapi.json` | 实测在线 `kimi-code-desktop/1.4.2`（Server **`2.7.2`**）拉取的权威 OpenAPI 3.0.3（101 条路径 / 131 操作，**Phase 1 主基线**） |
| `DOCS/samples/desktop-asyncapi.json` | 实测在线 `kimi-code-desktop/1.4.2`（Server **`2.7.2`**）拉取的权威 AsyncAPI 3.1.0（28 种最新 WS 帧，**Phase 1 主基线**） |
| `DOCS/samples/code-rc-live-capture-summary.md` | 公网 `code-rc.kimi.com` 实测抓包脱敏报告 |
| `DOCS/samples/openapi.json` | 本地 `kimi` CLI `2.4.1` OpenAPI 3.0.3（106 条路径，历史兼容对照） |
| `DOCS/samples/asyncapi.json` | 本地 `kimi` CLI `2.4.1` AsyncAPI 3.1.0（19 种旧版 WS 帧，历史兼容对照） |
| `DOCS/samples/server-api-official.md` | 官方 Server API 完整参考文档归档 |
| `DOCS/samples/README.md` | 已采集样本总索引 |
| `work/` | 中间临时文件目录（已加入 `.gitignore`） |

### 2.3 Phase 1（Session 01）新增交付物清单（全部完成）

| 路径 | 说明 |
| :--- | :--- |
| `DOCS/PROTOCOL.md` | 正式协议规范总册：三层路由、Cookie 与无 subprotocol WS 握手、HTTP 504/502/503/401/429 与业务码状态机、`GET /api/v1/meta` 探测与 `2.7.2` vs `2.4.1` 差异、全部 101 条 REST 路径与冒号动作、4+1 二进制流 Cookie 强制约束、全部 28 种 WS 帧及内置浏览器/交互 PTY 能力降级约定 |
| `commons/core_network/src/main/ets/models/ProtocolEnvelope.ets` | 统一信封 `ServerEnvelope<T>`、全量错误码枚举 `RemoteErrorCode`、`RemoteApiError`、`ConnectionHealthState`、`RemoteTargetContext` 与公共基础枚举 |
| `commons/core_network/src/main/ets/models/AuthAndDeviceModels.ets` | 中转层 `RelayUserProfile` / `RelayOAuthExchangeRequest` / `RcDevice`（`@ObservedV2`）、OAuth 设备码与额度模型、`ServerMeta`、`BuiltinCapabilityItem`（`@ObservedV2`）与全局响应式能力位 `ServerCapabilities`（`@ObservedV2`） |
| `commons/core_network/src/main/ets/models/WorkspaceAndSessionModels.ets` | `WorkspaceItem`（`@ObservedV2`）、`SessionSummary`（`@ObservedV2`）、按工作区聚合列表查询与响应、完整 `SessionAgentConfigPatch`、`SessionWarning`、`SessionEnvironmentInfo`、全局搜索与 `SshHostItem`（`@ObservedV2`） |
| `commons/core_network/src/main/ets/models/ConversationModels.ets` | 2.7.2 对话状态机模型：`TurnItemState`（`@ObservedV2` 含 `PlanReviewDisplay`）、`ConversationTurnState`（`@ObservedV2`）、`GoalState` / `TodoItemState` / `AgentRuntimeState`（`@ObservedV2`）、多模态 `PromptContentPart` 与 `:btw` 侧边提问响应 |
| `commons/core_network/src/main/ets/models/InteractionAndTaskModels.ets` | `InteractionState`（`@ObservedV2` 审批与 5 种结构化提问答案）、`TaskState`（`@ObservedV2` Shell/Subagent 实时任务流）与瞬态 `AgentNotice` |
| `commons/core_network/src/main/ets/models/WorkspacePanelModels.ets` | 文件树 `FsEntry` / `fs:read` / `fs:search` / `fs:grep`、Git 状态/PR/Unified Diff、回合文件历史、`TerminalSessionSnapshot` 与 `BrowserTabState`（`@ObservedV2` 含元素标注回传） |
| `commons/core_network/src/main/ets/models/SettingsAndCatalogModels.ets` | 模型别名与跨代切换确认规则 `ModelSwitchConfirmConfig`、供应商与目录、`GlobalConfigSnapshot` / `GlobalConfigPatch`（显式含 `hooks`）、Skills/Tools、MCP 管理/Inspect/OAuth 完整流与插件市场 |
| `commons/core_network/src/main/ets/models/WsProtocolFrames.ets` | 完整映射 Desktop `2.7.2` AsyncAPI 全部 28 种 WS 帧（7 上行命令 + 21 下行帧，含 6 种扁平全局事件）与 `WsEventListener` |
| `commons/core_network/src/main/ets/models/index.ets` | 模型目录统一导出桶文件 |
| `commons/core_network/src/main/ets/datasource/MockDebugScenario.ets` | 真机调试场景枚举 `MockDebugScenario` 与可选控制器接口 `IMockScenarioController` |
| `commons/core_network/src/main/ets/datasource/IRemoteDataSource.ets` | 统一数据源契约接口（8 大业务域、`selectTarget(deviceId, hostId?)` 第 3 层 SSH 透传上下文、`POST /auth/exchange`、MCP OAuth 完整流、认证二进制字节流拉取与 `ServerCapabilities` 能力守卫） |
| `commons/core_network/src/main/ets/datasource/index.ets` | 数据源契约目录统一导出桶文件 |

### 2.4 Phase 2（Session 02）新增交付物清单（全部完成，0 Error 编译通过）

| 模块 / 路径 | 说明 |
| :--- | :--- |
| 顶层配置与 `AppScope/` | `build-profile.json5`（`compileSdkVersion/targetSdkVersion: "26.0.0"`、`compatibleSdkVersion: "6.1.0(23)"`、注册全部 8 模块）、`oh-package.json5`、`hvigorfile.ts`、`hvigor/hvigor-config.json5`、`AppScope/app.json5`（`com.kimi.code.remote`）与分层图标资源 |
| `commons/core_design/`（HAR） | `Index.ets`、模块配置（含 `ohos.permission.DETECT_GESTURE`）、`DesignTokens.ets`（极简纸白 `#F2F3F7/#FFFFFF/#141518`、曜石深色 `#090A0D/#14161A/#F3F5F8` 与全部语义色/圆角/间距/字阶）、`MotionCurves.ets`（物理弹簧曲线工厂）、`MaterialGate.ets`（HDS `hdsMaterial` + `uiMaterial.ImmersiveMaterial` 双轨分流、关闭传 `uiMaterial.Material.empty`、`parseTier` 与 `deviceInfo.apiAvailable('26.0.0')` + `canIUse` 降级保护）、`BreakpointState.ets` / `BreakpointObserver.ets`（横纵双维断点与 4 形态判定）、`ContainerBreakpointReader.ets`（API 26 `ContainerReader` + `onAreaChange` 降级）、`HoldingHandObserver.ets`（`@ohos.multimodalAwareness.motion` 智感握姿封装与注销）、`StatusPlaceholderCard.ets`（统一空状态/504 休眠/错误/降级占位卡） |
| `commons/core_network/`（HAR 扩展，Phase 1 契约 0 修改） | `Index.ets`（完整 re-export Phase 1 `models/index` 与 `datasource/index` 及新增总线与 Mock）、`store/WorkspaceFocusStore.ets`（挂载 `AppStorageV2` 的跨模块状态总线）、`datasource/MockSeedData.ets`、`datasource/MockRemoteDataSource.ets`（完整实现 `IRemoteDataSource` + `IMockScenarioController`，覆盖 6 大逼真演示场景与流式 `item.delta` 模拟）、`datasource/DataSourceProvider.ets` |
| `commons/core_storage/`（HAR） | `Index.ets`、`preferences/AppPreferencesStore.ets`（挂载 `PersistenceV2` 持久化光感档位、深浅色、智感握姿与调试浮球开关）、`stubs/StoragePlaceholders.ets`（Phase 4 `AssetStoreKit` / 缓存槽位接口） |
| `features/feat_devices/`（HAR） | `Index.ets`、`route_map.json`（`feat_devices/detail`）、`DevicesSidebarStub.ets`（设备/SSH/会话列表占位并与总线联动）、`DeviceDetailRoutePage.ets` |
| `features/feat_chat/`（HAR） | `Index.ets`、`route_map.json`（`feat_chat/session_info`）、`ChatStageStub.ets`（流式输出/待审批/504 休眠/Plan/高危拦截/多选提问占位与 `@引用` 联动）、`ChatSessionInfoRoutePage.ets` |
| `features/feat_workspace/`（HAR） | `Index.ets`、`route_map.json`（`feat_workspace/file_preview`）、`WorkspacePanelStub.ets`（接入 `ContainerBreakpointReader`，承载文件树/Diff/示例浏览器/远程任务终端/状态 5 Tab 骨架）、`FilePreviewRoutePage.ets` |
| `features/feat_settings/`（HAR） | `Index.ets`、`route_map.json`（`feat_settings/about`）、`SettingsPanelStub.ets`（实时切换光感档位/深浅色/智感握姿/调试浮球并展示双轨能力报告）、`SettingsAboutRoutePage.ets` |
| `products/default/`（Entry HAP） | `module.json5`、`EntryAbility.ets`（全屏沉浸窗口、深浅色监听、偏好水合、`windowSizeChange`/`avoidAreaChange` 实时驱动断点与生命周期清理）、`pages/Index.ets`、`shells/AdaptiveRootShell.ets`、`shells/OuterMiniShell.ets`（326×326 外屏盯盘与单屏审批）、`shells/PhoneSingleShell.ets`（左侧抽屉 + 顶部 `HdsNavigation` + 底部浮动胶囊 `HdsTabs` + `HoldingHandObserver` 且在 `aboutToDisappear` 强制注销）、`shells/SplitBenchShell.ets`（≥ 840vp 自动收起底部 Tabs，区分 939×664 双栏与 ≥ 1200×800 平板三栏及居中光感设置模态窗）、`components/DebugScenarioOverlay.ets`（可开关的真机 6 场景调试悬浮球/面板） |

### 2.5 Phase 2 真实工具链编译与静态检查结果

- **标准编译命令**：
  ```bash
  export DEVECO_SDK_HOME="/Applications/DevEco-Studio.app/Contents/sdk"
  export JAVA_HOME="/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home"
  export PATH="$JAVA_HOME/bin:$HOME/.local/bin:$PATH"
  ohpm install --all
  hvigorw --mode module -p product=default -p buildMode=debug assembleHap --no-daemon
  hvigorw --mode module -p product=default -p buildMode=debug assembleHar --no-daemon
  ```
- **验证结果**：
  - `ohpm install --all`：通过，8 模块本地依赖 `@kimi/*` 解析完整。
  - `hvigorw assembleHap`：`BUILD SUCCESSFUL`，**0 Error、0 ArkTS Warning**，生成 `products/default/build/default/outputs/default/default-default-unsigned.hap`；经 `unzip -p` 实查，4 个业务 HAR 的 `routerMap` 路由均已自动合并进 HAP（`feat_devices/detail`、`feat_chat/session_info`、`feat_workspace/file_preview`、`feat_settings/about`）。
  - `hvigorw assembleHar`：`BUILD SUCCESSFUL`，全部 7 个 HAR 包编译打包 **0 Error**。
  - 架构红线审计：`features/*` 零横向 import、`commons/*` 零向上 import、零真实网络引擎代码（无 `RcpClient` / `RcSocketEngine` / `LiveRemoteDataSource`）、Phase 1 契约文件 0 改动、严格 ArkTS 零 `any`/`unknown`/`systemMaterial(undefined)`。
  - 已更新 `.gitignore` 忽略自动生成的 `BuildProfile.ets`，并清理 `.hvigor` 临时构建日志。

### 2.6 Phase 3（Session 03）HarmonyOS 7 原生 UI 重构与模拟器实测交付清单

#### 视觉基座与公共层增补（零破坏 Phase 1 协议契约）
| 路径 | 重构与增补内容 |
| :--- | :--- |
| `products/default/src/main/module.json5` | 开启 HarmonyOS 7 原生材质元数据 `ohos.arkui.UIMaterial.state = enable` |
| `commons/core_design`（`DesignTokens.ets` / `MaterialGate.ets`） | 全面对齐 `Kimi Code.app` 官方色板（月之亮面 `#FFFFFF` / 侧栏 `#F9FBFC` / 气泡 `#F5F5F5` / Kimi 蓝 `#1783FF`；月之暗面纯中性碳黑 `#121212` / `#292929` 零蓝偏色）；修正光感材质作用域仅挂于 `HdsNavigation` 与合法系统浮层，新增统一二级路由 `HdsNavDestination` 标题栏配置工厂，彻底消除 `Material inactive: out of scope` 告警 |
| `commons/core_network`（`IRemoteDataSource.ets` / `MockRemoteDataSource.ets` / `MockSeedData.ets` / `WorkspaceFocusStore.ets`） | 增补 `getAgentRuntimeSnapshot`、`listSessionTasks` 及额度（5h/7d）、消息排队/Steer、单条撤回 `/undo`、Turn Diff、边缘微流光等完整演示数据与跨面板状态联动 |
| `commons/core_storage`（`AppPreferencesStore.ets`） | 增补持久化字段 `pinnedSessionIds`、`agentCollapsePolicy` 与 `edgeAmbientGlowEnabled`（边缘微流光默认关闭） |

#### 四大业务 HAR 原生 UI 重构清单
| 模块 | 核心交付文件 | 关键能力 |
| :--- | :--- | :--- |
| **`features/feat_devices`** | `DevicesSidebarPanel.ets`、`SidebarChrome.ets`、`DeviceHallSheet.ets`、`SessionRowItem.ets`、`NewSessionPanel.ets`、`DevicesDialogSheets.ets`、`DevicesUiAtoms.ets`、`DevicesSidebarModels.ets`、`DeviceDetailRoutePage.ets` | 原生 `HdsSideBar` 上中下三段架构：顶部受控电脑切换卡（含永久演示电脑与设备大厅、HTTP 504 休眠友好状态卡、SSH 主机分组）+ 新建/搜索、中部进行中/已完成/按项目会话列表、底部固定 5h/7d 套餐额度紧凑卡与设置入口；二级路由 `feat_devices/detail` 升级 `HdsNavDestination` |
| **`features/feat_chat`** | `ChatStagePanel.ets`、`ChatStreamController.ets`、`ChatRowModels.ets`、`ChatComposerModels.ets`、`ChatInteractionModels.ets`、`ChatTextSegments.ets`、`ApprovalDock.ets`、`GoalAndModeStrips.ets`、`PromptQueueStrip.ets`、`ComposerCapsule.ets`、`ComposerActionSheet.ets`、`ComposerSheetPanels.ets`、`UserMessageCard.ets`、`AssistantMessageCard.ets`、`ReasoningCard.ets`、`ToolCallCard.ets`、`PlanReviewCard.ets`、`AskUserQuestionCard.ets`、`ChatSessionInfoRoutePage.ets` | 纸面文档流、思考/工具轻量化折叠、运行中排队与一键 Steer、单条撤回 `/undo`、修复气泡右缘裁切与回底胶囊遮挡；底部 32vp 极简输入浮卡（动态芯片区 + 吸顶智感握姿审批条 + `＋` / 无边框 `模型 · 思考强度` 灰字 / 发送停止）；`＋` 原生分级点选面板彻底告别手输 `@`/`/`，内置「选择电脑文件」（最近改动/浏览目录/搜索文件）、「上传手机文件」、模型/思考深度/权限分级点选、`Plan/Goal/Swarm/Tower` 与 Skills/常用操作；`feat_chat/session_info` 升级 `HdsNavDestination` |
| **`features/feat_workspace`** | `WorkspaceWorkbenchPanel.ets`、`GitDiffWorkbenchTab.ets`、`FilesWorkbenchTab.ets`、`TasksWorkbenchTab.ets`、`FilePreviewRenderer.ets`、`SideChatBtwModal.ets`、`WorkspaceModels.ets`、`WorkspaceUiKit.ets`、`FilePreviewRoutePage.ets` | 移除公网不可用的内置浏览器与交互式 PTY 终端页签，收敛为 3 核心页签：`改动`（默认，Git Diff + 本轮 Turn Diff）/ `文件`（目录树/搜索/多格式预览/一键引用回对话或全屏预览）/ `任务`（实时 `task.output` 日志流 + 子 Agent 状态与停止/转后台）；`:btw` 侧边提问收进顶栏入口并以四周留边居中悬浮小窗呈现；`feat_workspace/file_preview` 升级 `HdsNavDestination` |
| **`features/feat_settings`** | `SettingsCenterPanel.ets`、`SettingsCenterRoutePage.ets`、`SettingsAboutRoutePage.ets`、`AppearanceGroupPanel.ets`、`AccountQuotaGroupPanel.ets`、`DevicesSshGroupPanel.ets`、`ModelsProvidersGroupPanel.ets`、`ExtensionsGroupPanel.ets`、`SettingsNativeRows.ets`、`SettingsPrimitives.ets`、`SettingsSinkSheets.ets`、`SettingsUiTypes.ets` | 收敛为 5 个原生 `HdsListItemCard` 分组（外观与鸿蒙体验、账户与额度、电脑设备与 SSH、模型/供应商与默认权限、扩展与高级）；低频项（6 场景调试、已归档会话、协议信息）全部下沉二级入口；窄屏推入全屏 `HdsNavDestination`（`feat_settings/center`），展开态/平板弹出居中光感模态设置窗 |

#### 多形态壳层联调、真机级问题修复与零缓存构建
- **方案 A 壳层重构（`PhoneSingleShell.ets` / `SplitBenchShell.ets` / `OuterMiniShell.ets`）**：
  - 窄屏取消常驻底部 Tab 栏，采用单层沉浸式 `HdsNavigation` + 内层 `HdsSideBar` 边缘右滑抽屉，右侧工作区经 `bindSheet` 拉起。
  - 修复 `HdsSideBar` 包裹 `HdsNavigation` 导致的 `100001 Create NavDestination failed (wrong UIContext)` 路由黑屏根因：调整为 `HdsNavigation` 外层根容器 + `HdsSideBar` 内层主页容器，并清理 4 个业务 HAR `Index.ets` 中冗余路由页静态导出。
  - 将 `SideChatBtwModal` 提至 `HdsNavigation` 上层，彻底消除顶栏动态模糊轻度覆盖 `:btw` 弹窗标题问题；全部 5 个二级路由（`feat_settings/center`、`feat_settings/about`、`feat_chat/session_info`、`feat_workspace/file_preview`、`feat_devices/detail`）统一升级为 `HdsNavDestination` 并避让系统状态栏。
- **构建与边界锁终检**：
  - `hvigorw assembleHap --mode module -p product=default --no-daemon`：`BUILD SUCCESSFUL`，**0 Error、0 ArkTS Warning**，生成 `products/default/build/default/outputs/default/default-default-unsigned.hap`（4.5 MB）。
  - 边界锁静态扫描：全仓零 `RemoteCommunicationKit`/`NetworkKit`/`AssetStoreKit`/`ScanKit`/`LiveViewKit`/`ArkWeb`/`webSocket`/`webview` 导入、4 个业务 HAR 零横向 import、零 ArkUI V1 状态装饰器、零 `any`/`unknown`/`Object`。

#### Pura X Max HarmonyOS 7.0.0（API 26）模拟器实测验收结论
- **折叠窄屏（浅色 + 深色）**：实测并通过首屏（纯白/纯碳黑、单层顶栏完美避让状态栏与挖孔、纸面流与 32vp 极简浮卡、无气泡裁切与胶囊遮挡）、`HdsSideBar`（含 5h/7d 额度卡与设备大厅）、全屏 `feat_settings/center`（5 分组与主题切换）与 `feat_settings/about`、`＋` 分级点选面板与「选择电脑文件」、`bindSheet` 3 页签工作区、顶栏菜单唤起 `:btw` 四周留边悬浮窗，以及 `feat_chat/session_info` / `feat_workspace/file_preview` / `feat_devices/detail` 全部二级路由（截图留档于 `work/final_folded_v2/` 与 `work/final_folded_v3/`）。
- **展开内屏双栏（浅色 + 深色）**：实测并通过双栏首页（左对话 + 右常驻 3 页签 `改动`/Turn Diff/`文件`/`任务`）、顶栏「侧边提问」四周留边悬浮窗及点击外缘关闭、滑出 `HdsSideBar` 与设备大厅（含 HTTP 504 休眠友好状态卡与 SSH 主机）、居中光感模态设置窗与深浅色实时切换、`＋` 分级点选面板及「选择电脑文件」（最近改动/浏览目录），以及展开态推入 `feat_devices/detail` 与 `feat_workspace/file_preview` 二级路由（截图留档于 `work/final_unfolded/`）。
- **运行时日志核验**：全流程实测 `hilog` 零 `Material inactive: out of scope` 告警、零 `100001` 路由错误、零 `JsCrash` / 进程级 `E`/`F` 日志，`faultlogger` 零新增崩溃。

#### 2026-11-24 UI/UX、设置层级与交互闭环复审

- **输入与选择反馈**：`ComposerCapsule.ets` / `ComposerSheetPanels.ets` 的模型、思考强度、权限及 `Plan / Goal / Swarm / Tower` 选择均显示当前操作、处理中与成功/失败结果；输入框新增上下文百分比及空状态 `—`，会话信息页展示 tokens 与压缩操作。
- **三层配置边界**：`SettingsCenterPanel.ets` / `ModelsProvidersGroupPanel.ets` 明确区分本机应用偏好、受控电脑的新会话默认值、当前会话配置；`MockRemoteDataSource.createSession()` 仅让新会话继承默认模型、权限、Plan 与思考强度，旧会话不被改写；`ChatSessionInfoRoutePage.ets` 将当前模型改为只读并引导回输入框，会话权限与 YOLO 二次确认独立管理。
- **历史分叉与引用**：`ChatStagePanel.ets` 使用带会话作用域唯一键的 `List + ForEach`，历史任意已完成轮次按真实 `turnNumber` 分叉；新增 `ChatQuoteModels.ets`、`SelectionActions.ets`、`LinkOpener.ets`，用户/助手正文长按支持引用到对话、侧边追问与系统复制，内部引用协议不显示在用户气泡。
- **设置行实时刷新**：会话信息的思考强度与权限行提取为 `SessionSettingRow` V2 组件，通过 `@Param` 接收新值；实测 K3.1 Pro 为“高 → 最大 → 高”，不再出现数据已更新但文字停留旧值。
- **工作区与空状态**：`GitDiffWorkbenchTab.ets`、`FilesWorkbenchTab.ets`、`TasksWorkbenchTab.ets`、`SideChatBtwModal.ets` 重开时重置 `disposed`，切换会话时取消过期请求并清空旧文件、任务与审批状态；空任务不显示伪日志连接，空 Turn Diff 不显示演示回合。
- **Turn Diff 一致性**：`MockSeedData.ets` / `MockRemoteDataSource.ets` 提供真实 before/after 示例，不存在的回合返回未记录；`WorkspaceModels.ets` 统一处理文本末尾换行，避免把终止符误算为空白新增行。最终示例汇总 `+7/-5`，新增 `SideChatBtwModal.ets` 为 `+2/-0`。
- **周边体验**：完成任务停止确认、SSH/MCP 管理、搜索零结果、外屏多题问答防漏答、链接打开、Diff/日志复制等修复；保留既有品牌与布局，不新增网页原型、网络引擎或测试脚手架。

**本轮构建与静态检查**：

| 检查 | 结果与证据 |
| :--- | :--- |
| `hvigorw assembleHap` / `assembleHar` | 最终源码均 `BUILD SUCCESSFUL`，无编译错误；日志 `work/ux-final-hap.log`、`work/ux-final-har.log` |
| 边界锁 | `git diff --check` 通过；无 ArkUI V1 装饰器、`features` 横向 import、`commons` 向上 import、Phase 4 真实网络符号 |
| 模拟器运行日志 | `work/ux-validation/final-runtime.log`；应用进程无 JS 崩溃、无应用错误日志、无 `Material inactive: out of scope` 与 `100001` 路由错误 |
| 既有构建警告 | `MaterialGate.ets:314` API 26/23 兼容提示、`HoldingHandObserver.ets` 权限提示、未签名提示、HAR 本地依赖提示；不宣称零警告 |

**本轮模拟器 Mock 实测证据**：历史第一轮分叉 `work/ux-validation/fork-foreach.jpeg`；默认模型只影响新会话 `work/ux-validation/old-session-after-default.jpeg`、`new-session-default-inherited.jpeg`；长按引用 `work/ux-validation/final-long-press.jpeg`、`final-quote-chip.jpeg`；思考强度 `work/ux-validation/final-thinking-max.json`、`final-thinking-high.jpeg`；Turn Diff `work/ux-validation/final-turn-diff.jpeg`、`final-turn-added-file.jpeg`；空会话 `work/ux-validation/final-empty-session.jpeg`、`final-empty-turn-diff.jpeg`、`final-empty-tasks.jpeg`。全部验证均为模拟器 Mock，不代表真实 Kimi 远端联调；326×326 外屏、平板三栏、物理智感握姿传感器与真实 HDS 光学效果仍未覆盖。

### 2.7 Phase 3 第二轮体验减法重构（A 输入栏与会话入口 / B 消息操作 / C 设置页，2026-11-24，已构建安装待用户验收）

- **A 输入栏与会话级入口**（`ComposerActionSheet.ets`、`ComposerCapsule.ets`、`ComposerSheetPanels.ets`、`ChatSessionInfoRoutePage.ets`、`PhoneSingleShell.ets`、`SplitBenchShell.ets`）：
  - `＋` 面板收敛为文件选择/上传、任务模式（Plan / Goal / Swarm / Tower）与 Skills；模型、思考强度、权限与上下文合并进入「运行参数」面板，支持从上下文圆环直达上下文区块；最近一轮弹层 polish 调整默认展开模型、思考/权限/手动压缩默认收起、等宽等高居中选项、首击高度稳定与展开态 popover 贴合点击位置。
  - 会话分叉与导出移入双壳层顶栏会话菜单，重载配置、当前会话 Skills 与会话评分移入会话详情页（`core_network` 尚无 rating 提交接口，评分保持诚实不可提交提示，不伪造提交；HAR 兼容导出面板保留）。
- **B 消息操作**（`UserMessageCard.ets`、`AssistantMessageCard.ets`、`SelectionActions.ets`、`ChatStagePanel.ets`）：
  - 用户气泡删除 `⋯` / 内联菜单与 `menuOpen` / `undoArmed` 状态，改为长按系统上下文菜单（复制、选择文本、引用、侧边提问、可分叉时从此处分叉、危险色撤回本轮），撤回改走系统确认弹窗。
  - 助手回复常驻仅保留复制（成功短暂变对勾）与可分叉时分叉两个 40vp `sys.symbol` 图标并补全 `accessibilityText`，删除常驻引用/追问/撤回文字按钮与 `onUndo` 透传；长按正文提供复制、选择文本、引用、侧边提问与可分叉时分叉；代码块复制保留，流式中零操作。
  - 正文默认 `TextSelectableMode.UNSELECTABLE` + `CopyOptions.None` 优先响应 `bindContextMenu(ResponseType.LongPress)`；点击「选择文本」后切换至 `SELECTABLE_UNFOCUSABLE` + `CopyOptions.LocalDevice`，延迟调用 `TextController.setTextSelection(0, len, { menuPolicy: MenuPolicy.SHOW })` 展示 `editMenuOptions`（引用到对话 / 侧边提问 / 系统复制），并在动作完成、选区清空或点「完成」后恢复默认态。消息卡片内「追问 / 侧边追问」统一更名为「侧边提问」。
- **C 设置页重构**（`features/feat_settings/**`）：
  - 首页收敛为顶部独立账号卡（Kimi 账号、套餐、额度摘要）+「这台手机」（外观与交互、关于）+「电脑 · {当前电脑名}」（新会话默认值、扩展、设备与 SSH），移除编号、分组副标题、行内解释、原地展开手风琴与旧转发壳/面板（删除 `SettingsPanelStub.ets`、`SettingsSinkSheets.ets` 与 5 个旧 `*GroupPanel.ets`）。
  - 窄屏通过 `route_map.json` 推入 7 个原生 `HdsNavDestination` 二级页（`feat_settings/{account,appearance,about,developer,defaults,extensions,devices}`），展开态在 `SplitBenchShell` 现有居中模态内左右推入与返回；新会话默认值页仅保留「仅影响之后新建的会话，不改变已打开的会话」单条提示。
  - 调试与协议诊断、6 场景浮窗与模拟握姿统一下沉至「关于 → 开发者选项」，删除「默认关闭」等矛盾描述；移除当前会话评分与当前工作区 Skills 激活，保留全局 MCP、Skills 合并/额外目录配置、Hooks、WebBridge 能力与设备/SSH/归档维护。

**本轮构建、打包与安装验证（仅实现 / 构建 / 安装，未做交互实测）**：

| 检查 | 结果与证据 |
| :--- | :--- |
| `hvigorw assembleHap` | `BUILD SUCCESSFUL`，产出 `products/default/build/default/outputs/default/default-default-unsigned.hap`（0 Error，仅既有 API 26/23 与未签名提示） |
| `hvigorw assembleHar` | `BUILD SUCCESSFUL`（全部 7 个 HAR 编译打包通过，0 Error） |
| HAP `route_map.json` 校验 | `unzip -p` 确认合并 11 条路由，含 `feat_settings/{center,account,appearance,about,developer,defaults,extensions,devices}` 全部 8 条设置路由 |
| 静态边界锁 | `git diff --check` 通过；无 ArkUI V1 装饰器、`features` 横向 import、残留 `追问` / `默认关闭` / `menuOpen` / `undoArmed` |
| 设备安装 | `hdc -t 127.0.0.1:5555 install -r default-default-unsigned.hap` 返回 `install bundle successfully.`（已安装到当前 Pura X Max 模拟器） |
| 验证边界 | **本轮未运行最终交互验收、双形态深浅色截图矩阵与新包 hilog 检查**（按用户指令留由用户亲自实测）；已有 `work/ux-validation/round2-*` 证据完整保留，未新增验收截图；真实远端联调、外屏 `326×326`、平板三栏与物理智感握姿传感器仍未覆盖；未执行 `git commit` |

### 2.8 Phase 3 终版交互精修与「子代理详情面板」（2026-11-24，已双形态实测通过）

- **实测精修**：
  - [AdaptiveRootShell.ets](products/default/src/main/ets/shells/AdaptiveRootShell.ets) 补齐边缘微流光 `.enabled(false)` 防触控拦截并微调待机/流式透明度。
  - [PhoneSingleShell.ets](products/default/src/main/ets/shells/PhoneSingleShell.ets)、[SplitBenchShell.ets](products/default/src/main/ets/shells/SplitBenchShell.ets)、[SettingsCenterPanel.ets](features/feat_settings/src/main/ets/components/SettingsCenterPanel.ets) 与 [SettingsSubpagesRoutePage.ets](features/feat_settings/src/main/ets/pages/SettingsSubpagesRoutePage.ets)：从侧栏点击「套餐额度」进入「账号与额度」后，点 `<` 返回直接回到呼出的左侧侧边栏。
  - [SettingsNativeRows.ets](features/feat_settings/src/main/ets/components/common/SettingsNativeRows.ets) 新增 `SettingsMenuItemRow`，将外观与交互、中转区域、模拟握姿全部 5 处下拉菜单锚定至右侧数值与箭头区域并采用 `Placement.BottomRight`。
- **子代理详情面板（零横向依赖、复用真实协议接口）**：
  - `core_network`：[WorkspaceFocusStore.ets](commons/core_network/src/main/ets/store/WorkspaceFocusStore.ets) 新增子代理浮窗状态与折叠工作区 Sheet 恢复标志；[MockSeedData.ets](commons/core_network/src/main/ets/datasource/MockSeedData.ets) 与 [MockRemoteDataSource.ets](commons/core_network/src/main/ets/datasource/MockRemoteDataSource.ets) 为 `agent-linter-sub-01` / `agent-protocol-sub-02` 补齐委派指令、思考链、工具调用和结论轨迹，并修正 `unsubscribeSession` 仅在退订主 Agent 时停定时器。
  - `feat_workspace`：新增 [SubagentDetailModal.ets](features/feat_workspace/src/main/ets/components/SubagentDetailModal.ets)（居中光感浮窗、多子代理顶部左对齐胶囊切换、`subscribeSession` + `listAgentTurns` 实时轨迹、可折叠思考与工具日志、运行中二次确认停止/转后台、复制回显与「引用到主对话」）；[TasksWorkbenchTab.ets](features/feat_workspace/src/main/ets/components/TasksWorkbenchTab.ets) 为子代理任务行新增「查看过程 ›」直达入口。
  - `feat_chat` & 双壳层：[ChatRowModels.ets](features/feat_chat/src/main/ets/models/ChatRowModels.ets) 保存 `primarySubagentId` / `primarySubagentTaskId`，[ToolCallCard.ets](features/feat_chat/src/main/ets/components/cards/ToolCallCard.ets) 新增子代理入口卡片（`查看过程`）；`PhoneSingleShell` 与 `SplitBenchShell` 统一挂载 `SubagentDetailModal`（窄屏从工作区任务 Sheet 点进关闭后自动恢复任务 Sheet）。
- **构建与实测证据**：`assembleHap` 与 `assembleHar` 均 `BUILD SUCCESSFUL`（203 tasks）；Pura X Max 展开双栏与折叠窄屏（浅/深色）实测通过，截屏与日志归档于 `work/ux-validation/round4-verify/`、`round5-verify/`、`round6-subagent/`；`hilog` 零应用崩溃、零 `Material inactive: out of scope` 告警、零路由错误。

### 2.9 Phase 4（Session 04）真实网络、认证与本机协议联调（2026-11-24）

- **凭证与偏好**：`commons/core_storage/src/main/ets/vault/AuthVault.ets` 使用 AssetStoreKit 保存会话凭证；`AppPreferencesStore.ets` 增加配对、区域、Demo/Live 与目标恢复信息及显式 `PersistenceV2.save()`；`commons/core_storage/Index.ets` 导出。
- **网络传输**：`commons/core_network/src/main/ets/transport/` 新增 `JsonCodec.ets`、`AuthCredentialBridge.ets`、`RouteBuilder.ets`、`RcpClient.ets`、`LiveWsDecoder.ets`、`RcSocketEngine.ets`，实现中转/设备/SSH 三层路由、请求 ID、鉴权 REST 与二进制流、504 休眠映射、无 subprotocol WebSocket、10 秒 ping、25 秒重连及 16ms 增量批刷。
- **真实数据源**：新增 `LiveRemoteDataSource.ets`、`LiveAuthAndWorkspaceMappers.ets`、`LiveConversationMappers.ets`、`LiveRequestEncoders.ets`；更新 `DataSourceProvider.ets`、`datasource/index.ets`、`commons/core_network/Index.ets` 与 `WorkspaceFocusStore.ets`，在不改动既有 UI 架构的前提下切换 Mock/Live。
- **登录、配对与入口**：`feat_devices` 新增 `RelayWebLoginSheet.ets` 并更新 `DeviceHallSheet.ets`、`DevicesSidebarPanel.ets`、`Index.ets`；`feat_settings` 更新 `AccountQuotaSubpage.ets`；`products/default` 更新 `AdaptiveRootShell.ets`、`EntryAbility.ets` 与 `module.json5`，接入 ArkWeb 登录、ScanKit 扫码、凭证恢复和 Demo/Live 切换。
- **联调修复**：`ChatStreamController.ets` 在重建 rows 前 flush 增量，并在原地刷新后恢复订阅，避免 Mock/Live 切换或健康状态刷新使初次订阅失效；`EntryAbility.ets` 以显式 `IAuthCredentialProvider` 实现消除 ArkTS 结构化类型冲突，不让 `core_storage` 反向依赖 `core_network`；设备未水合但健康状态在线时不再误显示离线。
- **协议文档**：`DOCS/PROTOCOL.md` 与 `DOCS/samples/code-rc-live-capture-summary.md` 明确普通非隐身 WebView 使用 `webview.WebCookieManager.fetchCookieSync(origin, false)`，第二参数必须与 WebView 隐身状态一致。

| 检查 | 结果与证据 |
| :--- | :--- |
| 最终 HAP | `BUILD SUCCESSFUL`，89 tasks；日志 `work/ux-validation/phase4-network/hap-build.log` |
| 最终 HAR | `BUILD SUCCESSFUL`，203 tasks；日志 `work/ux-validation/phase4-network/har-build.log` |
| 安装与启动 | 当前最终包安装到 Pura X Max 模拟器，`install bundle successfully` / `start ability successfully` |
| 本机真实协议通路 | 鸿蒙 App 实际发出带 Bearer 与 `x-request-id` 的 REST；WebSocket 无 subprotocol 握手、会话订阅、10 秒 ping/pong、流式增量合并与断线重连均通过 |
| 状态恢复 | 配对后重启恢复 Live 会话、模型和上下文；Demo 回切及「账号与额度 → 切换到真实远程」复用已存凭证恢复均通过 |
| 导出 | 顶栏「导出记录」实际调用带鉴权 `POST /api/v1/sessions/live-session-phase4/export`，系统保存面板出现，ZIP 已保存到模拟器 `Documents` |
| 系统能力入口 | 系统扫码页实际拉起并可返回；ArkWeb 实际加载官方 `code-rc.kimi.com` 登录页，未输入线上账号或执行线上授权 |
| 最终运行日志 | `work/ux-validation/phase4-network/final-runtime.log` 未检出 JS 崩溃、`Material inactive: out of scope`、`100001 Create NavDestination failed`、Cookie 或 Bearer 明文；模拟器无 `faultlogger` 命令，不能声称本次取得 faultlogger 报告 |

**截图与协议证据**：`live-connected.jpeg`、`live-stream-complete.jpeg`、`final-unfolded-dark-live.jpeg`、`final-unfolded-dark-sidebar.jpeg`、`final-unfolded-dark-scan.jpeg`、`final-unfolded-dark-login.jpeg`、`final-unfolded-dark-demo.jpeg`、`final-live-from-settings.jpeg`、`final-unfolded-light-settings.jpeg`、`final-unfolded-light-live.jpeg`、`final-live-session-menu.jpeg`、`final-live-export-result.jpeg`、`final-unfolded-light-export-saved.jpeg`，均位于 `work/ux-validation/phase4-network/`；完整早期配对/流式/心跳/重连记录为 `protocol-stub-stream-reconnect.jsonl`，校正设备 ID 后的最终会话及导出记录为 `protocol-stub.jsonl`。

**验证边界**：以上网络结果来自本机 HTTP/WebSocket 协议桩，不是真实线上账号或真实电脑 `kimi rc` 验收；真机摄像头扫码、手机附件实际上传、最终包折叠窄屏新截图、326×326 外屏、平板三栏、物理智感握姿及真机 HDS 光学表现仍未覆盖。未执行 `git commit`。

#### 登录入口、OAuth 新窗口与退出状态修复（2026-11-24）

- `WorkspaceFocusStore.openAuthLoginSheet()` 会先关闭抽屉、设备大厅、设置模态与调试展开态，再开启登录 Sheet，修复设置页点击登录后仅退回设置首页的问题。
- `RelayWebLoginSheet.ets` 开启并接管 ArkWeb `onWindowNew`：第一个空 `window.open` 仅标记本次授权开始，取得真实 HTTPS OAuth 地址后通过 `UIAbilityContext.openLink()` 调起系统浏览器；阻止非 HTTPS 地址，保留原网页设备码轮询和返回 App 后 Cookie 检测。未开始本次授权时，页面加载与定时器均不保存 Cookie，避免退出后旧 ArkWeb 凭证被自动回写并回登；未保存到 AssetStoreKit 的旧 Web Cookie 会先过期清理。
- `AccountQuotaSubpage.logout()` 即使服务端 logout 暂不可达也清理本机中转与本机直连凭证，偏好保存为 `live_relay` 并进入 `DataSourceProvider.switchToLoggedOutRelay()`，不再自动切换 Demo；账号无资料时显示「未登录」。`EntryAbility.restoreRemoteSession()` 在 Live 偏好无对应凭证时恢复为明确的未登录状态，只有显式 `mock_demo` 才进入演示。
- 最终 `assembleHap` 与 `assembleHar` 均 `BUILD SUCCESSFUL`，日志为 `login-fix-final-hap-build.log` / `login-fix-final-har-build.log`；新 HAP 已安装到 Pura X Max 模拟器。
- 实测从账号页打开登录层、点击网页「登录」调起系统浏览器授权确认页，返回 App 后保持等待授权：`auth-fix-final-login-entry.jpeg`、`auth-fix-final-system-oauth.jpeg`、`auth-fix-final-awaiting-authorization.jpeg`。
- 本机 Live 连接退出后等待 6 秒仍显示「登录后选择会话」；强制停止并重启后等待 7 秒仍保持未登录，不回 Demo、不恢复旧真实会话；关闭登录层后的主界面和账号页分别为「登录后选择会话」与「真实远程 / 未登录 / 需要登录」。证据：`auth-fix-logout-stable.jpeg`、`auth-fix-restart-logged-out.jpeg`、`auth-fix-main-logged-out.jpeg`、`auth-fix-account-logged-out.jpeg`。
- 最终 `login-fix-final-runtime.log` 未检出 JS 崩溃、应用错误、`Material inactive: out of scope`、路由错误、ArkWeb `window open failed`、Asset 删除失败或凭证明文；`git diff --check` 通过。以上截图与日志均位于 `work/ux-validation/phase4-network/`。
- **线上边界**：仅验证到达真实 OAuth 授权确认页，没有代替用户点击最终账号授权确认，因此真实线上账号授权完成、Cookie 写入与真实电脑连接仍待用户验收。

### 2.8 多轮 UI 收敛、全链路性能优化与远程实测闭环（M1–M17，2026-11-25）

全部 17 项任务（14 项代码构建 + 3 项只读调研/回归）均已完成独立审查并合入本地 `main`（基线 `ae50ff7` → 合并提交 `34aea7b`）：

| 任务 | 合并提交 / 状态 | 覆盖模块 | 核心交付内容 |
| :--- | :--- | :--- | :--- |
| **M1** | `47ab3c5` | `feat_chat` | `auto` 折叠策略下思维链与工具调用（含失败 Bash）默认折叠；连续工具调用合并为 `ToolGroupCard`；`NotifyUserCard` 去蓝卡改普通正文 + 状态点；保留上翻历史不自动拉回底部与分页锚点 |
| **M2** | `a77cc12` | `feat_chat`、`core_storage` | 权限改为输入框常驻小图标点按切换且不可被 `×` 取消；模型选择器默认收起，补齐搜索、按供应商分组与收藏置顶持久化，移除模型行「强制思考」标记 |
| **M3** | 调研关闭 | 只读调研 | 10 条交互路径模拟器实测与可复用测帧口径（`hitrace -t 6 -b 65536 --overwrite ace graphic` + `H:SendCommands`），报告位于 `.tower/comms/inbox/20261125-perf-survey-tower-survey-summary.md` |
| **M4** | `c791ad2` | `core_design` | 拆分语义色令牌（`accentPrimary` / `accentLink` / `selectionFill` / `selectionIndicator` / `progressFill` / `progressTrack` / `statusNeutral`），新增 `PressableRow` 与字号/行高/圆角尺寸令牌 |
| **M5** | `9116051` | `feat_workspace` | 三页签改 `Tabs + TabContent` 按需挂载并保留已访问页签滚动态；Diff/文件树/搜索改 `List + Repeat.virtualScroll`；`SubagentDetailModal` 同步默认折叠并原地复用；`GitDiffWorkbenchTab` 补齐「本轮改动」自动定位首差异文件与三态 |
| **M6** | `ddfde53` | `feat_settings` | 设置中心 7 段请求并发经单一 `@Local summary` 快照一次性写入；扩展/账号额度/默认值/设备页并行化、补齐三态与 250ms mutation 合并；扩展页 4 组列表虚拟化 |
| **M7** | `82898d1` | `feat_devices`、`products/default` | 设备大厅与新建会话弹层改 `FIT_CONTENT` 且整卡 ≤ 90% 视口；侧栏重载改 260ms 合并 + 520ms 抽屉避让 + 四路并发及稳定键原地对账；修复抽屉闪隐与软键盘重命名按钮裁切 |
| **M8** | `8008972` | `feat_chat` | 切会话历史/交互/队列及会话详情并发并按修订号独立提交、`runtime` 后台重试不阻塞首屏；＋面板 Skill 首屏 6 条、模型选择器首屏 ≤ 10 行；流式与跟底统一 32ms 限频并补切会话骨架 |
| **M9** | 调研关闭 | 只读回归 | M1–M8 合包模拟器回归与测帧验证 |
| **M10** | `8fe5863` | `core_storage`、`core_network` | 共享存储与偏好扩展：工作区置顶/自定义顺序、通知与实况窗开关、隐藏演示入口开关、应用更新检查及来源隔离 |
| **M11** | `ab0f0f8` | `feat_chat` | 聊天空态/引导态、上下文压缩条默认折叠与弹窗摘要、权限稳定性及流式边界修复 |
| **M12** | `41f85b9` | `feat_devices` | 侧栏运行中项目置顶排序、工作区置顶与自定义排序、设备弹窗与交互修复 |
| **M13** | `caf0911` | `feat_settings` | 关于页署名与版本信息、应用更新检查、隐藏演示模式切换与通知/实况窗偏好设置 |
| **M14** | `34aea7b` | `products/default` | 边缘微流光按运行态门控并停止即卸载；系统通知（前后台/当前会话/偏好门控、同应用审批广播直批与随机标识校验、提问/完成 Want 跳转）；`EntryAbility` singleton 冷热启动路由；API 26 `LiveViewKit` 实况窗与降级清理；重连对账与并发/代次隔离 |
| **M15** | 调研关闭 | 只读调研 | HarmonyOS 开发者公测分发与共享机制调研 |
| **M16** | `f101213` | `commons/core_network` | 隔离 SSH 远程主机代理 HTTP 502/503/504 不触发全局 `HOST_SLEEPING`；`RcpClient.uploadMultipart` 补齐可选 UTF-8 `name` 字段；`LiveRemoteDataSource.abortPrompt` 将 `40903` 收敛为 `false` |
| **M17** | `5c49d8d` | `features/feat_chat` | 按模型整轮回复（跨无可见新用户提问的连续 turns）合并底栏复制（整轮正文）与分叉（末轮 `turnNumber`），过滤空不可见 opener 气泡并直接绑定 `@Trace`；移除 Phase 3 假附件预设，接入鸿蒙原生 `PhotoViewPicker` / `DocumentViewPicker` + `fileIo` 真实上传并按 `image`/`video`/`file` 协议编码（显式传 `hostId`、移除 chip 尽力删远端暂存）；新增按目标+会话隔离的客户端待发队列 `LocalPromptQueueStore`，支持实时取消、编辑回填（含文本/附件/技能/引用）、运行中插队（`POST /steer`）、正常完成自动发队头，远端队列项仅展示可用「插队」 |
| **集成修复** | 工作区未提交 | `feat_devices` | `DevicesSidebarPanel.setActiveSessions` 仅在演示模式写入 `focus.hasRunningSession`，正式模式交由 `RemoteNotificationCoordinator` 独占维护，避免侧栏局部列表覆盖全局运行态与边缘微流光 |

**合并后整体验证结果（`main` `34aea7b` + 工作区集成修复）**：
- **Node 单测（47/47 全通过）**：
  - `commons/core_network/tests/remote-requests.test.mjs`：10/10
  - `features/feat_chat/tests/chat-remote-ux.test.cjs`：13/13
  - `products/default/tests/remote-notifications.test.cjs`：24/24
- **干净全量构建**：`hvigorw clean --no-daemon && ohpm install --all && hvigorw --mode module -p product=default -p buildMode=debug assembleHap --no-daemon` → `BUILD SUCCESSFUL in 14 s 278 ms`（89/89 全量执行，0 Error），`unzip -tq` 完整性校验通过，产物 `products/default/build/default/outputs/default/default-default-unsigned.hap`（7.7 MB，SHA-256 `a86aebc20b64e9a6092474c6079419fa265d37b513f0365bdb88ac2a92ff46a2`）。
- **验证边界**：本轮未在合并后的整包上启动模拟器或真机进行 UI 交互与线上服务器联调；真实系统通知派发与锁屏/胶囊实况窗呈现、手机相册与文档选择器实机上传、真实线上多 turn 回复合并与本地/远端队列联调、大规模目录帧率及跨形态（深色、`326×326` 外屏、平板三栏、真机 HDS）均留给独立测试会话验收。

### 2.10 多模型联合深度审计、五大工作包（A–E）修复与 API 26 双宿主协议桩实测闭环（2026-11-26）

- **联合审计与交叉评议**：由 DeepSeek V4.1 Flash（API 26 模拟器 + 双宿主协议桩实测探查）、GLM-5.3 Flash（移动端触控 UX、键盘与状态机审计）、GPT-6.2 Sol（2.7.2 OpenAPI/AsyncAPI 协议契约、生命周期与多宿主并发竞态审计）独立探查后交叉辩论定稿（报告位于 `work/multi-model-audit/`）。
- **五大工作包全栈修复与 GLM 独立复审**：
  - **工作包 A（`commons/*`）**：新增 `RelayTargetStore.ets`（按区域+账号槽位隔离目标记忆）、`TaskOutputCursor.ets`（UTF-8 字节游标去重续传）、`DocumentSave.ets`（公共 `DocumentViewPicker` 安全分块落盘）；`DataSourceProvider` 引入 `RemoteSourceSnapshot` 异步归属快照、引用计数会话订阅与 `disconnectLocalDirect` 凭证隔离；`LiveRemoteDataSource` 修复 `selectTarget` 504/并发竞态现场保留、`updateSessionProfile` 增量合并保留 `context/goal`、MCP 2.7.2 顶层请求体与草稿 `server.name`、`stopTask/backgroundTask` 即时回写 `taskCache`。
  - **工作包 B（`feat_chat`）**：结构化提问卡选项高度与滚动可达性、`PlanReviewCard` 方案选择与底部避让、审批/提问/Plan 提交失败反馈与 `40902` 已处理自动对账收敛、主会话 `main` Agent 严格隔离（不让 `:btw` / 子代理空帧冲掉 `19%` 上下文与 Goal）、`turnIndex === 0` 分叉、`40911` / `40932` 撤回区分、队列幂等确认与账号隔离、运行参数弹层实时刷新摘要。
  - **工作包 C（`feat_workspace`）**：新增 `WorkspaceFileActions.ets` 打通工作区与全屏预览真实文件下载落盘（三态反馈 + 迟到拦截），`FilePreviewRenderer` 支持带鉴权图片 `PixelMap` 与沙箱 PDF 预览及释放，`TasksWorkbenchTab` `@Local` 实时连接徽标与 `SubagentDetailModal` 主 Agent `task.list` 过滤 + `killed`（「已停止」）状态胶囊，`WorkspaceWorkbenchPanel` 补齐 `todo` / `task.list` / `task` 主 Agent 门控，`SideChatBtwModal` 补齐软键盘滚动区、布局后自动贴底跟读与上翻历史暂停。
  - **工作包 D（`feat_devices` + `feat_settings`）**：电脑级设置（模型/供应商/MCP/Skills/Hooks/用量）显式绑定受控本机 `hostId = ''`、SSH 主机 504 切换不锁死当前焦点、侧栏搜索上限收敛至 `pageSize: 50`、新建空标题会话兜底「新会话」并立即可见、`WorkspaceSortSheet` 星标/上下移即时响应式刷新、直连断开不清除公网中转 Cookie。
  - **工作包 E（`products/default`）**：修复系统通知 `autoDeletedTime: undefined` 与空 `actionButtons: []` 导致的 `401` 发布失败、直批安全分级（普通二元审批可直批，高危与 Plan 回跳原卡二次确认）与七重路由/代次校验、系统返回键优先关闭 `SubagentDetailModal` 并恢复工作区 Sheet、新增 `ShellControls.ets` 打开抽屉前主动收起软键盘。
- **验证与实测证据**：
  - 全量 Node 单测 **106/106 通过**（`remote-requests.test.mjs`、`chat-remote-ux.test.cjs`、`remote-notifications.test.cjs`）；`git diff --check` 通过；全仓零跨 `features/*` 依赖、零 V1 装饰器、零 `any`/`unknown`/`Object` 类型标注。
  - 7 个 HAR 与 debug HAP（SHA-256 `a612ace6150f9621e950d9a9bc5fe7eb50d3e6217e1143a831e0ecfb7e65b713`）零错误、零 `@Monitor` 告警编译通过。
  - 本机 API 26 模拟器（`127.0.0.1:5555`）+ 双宿主协议桩完成 31 项整包回归与收口复测（截图与协议轨迹位于 `work/multi-model-audit/post-fix-regression/` 与 `work/api26-last-regressions/`），`hilog` 零 JS 崩溃、零 `Material inactive: out of scope`、零路由创建错误；模拟器已清理解绑并切回「示例演示模式 + 月之亮面」。

### 2.11 真实 `kimi v2.4.1` 联调体验问题全量修复与模拟器端到端实测闭环（2026-11-26）

围绕用户真实使用反馈的 8 项体验与协议问题完成全链路修复与 Mate 90 Pro（HarmonyOS 7.0 API 26）模拟器直连本机 `kimi v2.4.1` 端到端实测验收：
- **电脑端会话操作侧边栏秒级同步 & 新建会话兼容（`core_network` + `feat_devices`）**：修复全局 WS `__global__` 会话信封解包与 `event.session.created` / `archived` / `restored` / `deleted` / `session.meta.updated` / `event.session.work.changed` 增量映射；侧边栏订阅全局会话事件原地秒刷（电脑端归档并新建会话 < 1s 即时同步）；`createSession` 空标题省略并同时携带 `cwd` 与 `metadata.cwd`，无工作区或 SSH 主机新建会话自动解析主目录。
- **实时流订阅、运行中消息排队自动发送与一键插队 Steer（`core_network` + `feat_chat`）**：
  - 修复 `legacy_2_4` 模式下 WS 订阅报文为标准 `subscribe`（`session_ids` + `agent_filter`），补齐 `turn.started` 内置用户 `prompt` / `promptId` 具象化与队列确认、多工具步骤增量分段、`t<N>` 与 `<N>` 跨 REST/WS `turnId` 归一合并、仅含 `contextTokens` 的增量 `agent.status.updated` 映射为 `WsContextFrame` 不冲掉 `running` 态，以及 `/transcript` `meta.agent` 与 `/status` 运行态水合。
  - 修复初始空串 `model` / `thinking` 触发 `POST /prompts` `40001` 校验失败；补齐 `ChatStreamController` 的 `queueRuntimeIdle` 与入队绑定；修复 `kimi v2.4.1` 下 `POST /sessions/{id}/steer` 被 `fsAction` 通配路由返回 `HTTP 200 {code:40001, msg:"unsupported action: steer"}` 拦截的问题，自动降级为 `POST /prompts` + `POST /prompts:steer` 并在真实长耗时工具执行中途实测插队与自动续发通过。
- **原生 Markdown 表格与数学公式渲染（`feat_chat`）**：在 `ChatTextSegments` 与消息卡片中支持 GFM 表格（列对齐、表头高亮、横向滚动与一键复制表格）及行内 `$...$` / 块级 `$$...$$` LaTeX 公式排版与复制。
- **上下文图片内联展示、全屏多图左右滑动预览与一键引用（`feat_chat`）**：新增 `ChatContextImages.ets`、`ContextImageThumbnail.ets`、`ContextImageGalleryModal.ets`，支持工作区图片、会话媒体与上传附件在上下文内联缩略图展示、右下角快捷 `引用`、点击进入支持双指缩放与左右滑动切图的全屏预览（避让 `HdsNavigation` 顶栏），以及从缩略图或全屏一键引用回输入框芯片区。
- **输入框长文本、模型面板精简、原生 OAuth 登录、浅色状态栏与问题反馈（`feat_chat` + `feat_devices` + `feat_settings` + `products/default`）**：解除底部 `ComposerCapsule` `TextArea` 长文本截断并支持多行滚动；移除模型运行参数面板内冗余权限区块并修复切换模型对勾即时刷新与公网 `%2F` 编码兼容；新增 `RelayOAuthDeviceClient.ets` 重构 `RelayWebLoginSheet.ets` 为应用内原生 OAuth 设备码授权 + `/auth/exchange` 换取 `code-rc-session` Cookie（告别内嵌网页登录，保留凭证粘贴兜底）；对齐浅色模式顶栏状态栏深色图标与本机直连态文案；在 `AboutSubpage.ets` 增补「提交问题反馈」与诊断摘要入口。
- **验证证据**：全仓单元测试 **118/118 通过**，`git diff --check` 通过，Hvigor 打包 HAP 安装至 API 26 模拟器完成全场景真服务联调与逐图视觉核验（截图与布局快照位于 `work/ux-validation/live-e2e-final/`），`hilog` 零 `JsError`、零 `Material inactive: out of scope` 告警。

### 2.12 富文本协议脱壳、原位划词选择与手机端子代理直达升级（2026-11-27）

- **协议脱壳与子代理全量汇聚（`commons/core_network`）**：
  - 修复 `ChatQuoteModels` 反斜杠引用往返与空摘要分隔符；完成 `v2.4` 三类 XML 注入回合脱壳（`task` `<notification>` 归位轻量通知条、`cron` `<cron-fire>` 与 `skill_activation` `<skill-loaded>` 保留干净正文与来源、纯 `<system-reminder>` 隐藏并保留附件）。
  - 补齐 `v2.4.1` 历史 `data.tasks` / `data.agents` / `agentRefs`（含 camelCase `taskId`/`state`/`agentId`/`thinkingEffort`/`resultSummary`）与 `v2.7.2` 实时/历史子代理统一汇聚缓存（`discoveredTaskCache` + `mergeSessionTaskLists`），并补齐 Todo `content`/`text` 字段兜底；在 `WorkspaceFocusStore` 新增会话子代理摘要状态。
- **富文本原位划词与手机端子代理直达 UI（`features/feat_chat`、`features/feat_workspace`、`products/default`）**：
  - `RichMarkdownContent.ets` 支持 `***` 粗斜体、词边界 `__` 强调、安全行内 HTML 剥离、已勾选任务框 `\uFE0E` 文本变体，API 26 使用 `SelectionContainer` 整条原位划词，API < 26 降级态合并连续普通段落保留跨行划词；修复 `UserMessageCard` 纯附件/图片气泡与 `SideChatBtwModal` 用户气泡不再回退暴露 `kimi-code-composer://` 原始串；统一消息底栏 `'···'` 图标、修复 `LinkOpener` 文件链接路径解析、清理 `MessageTextSelectSheet` 死代码，并在 `module.json5` 补声明 `ohos.permission.VIBRATE`。
  - 将 `Agent` / `AgentSwarm` 子代理启动行排除在 `ToolGroupCard` 折叠分组外，在 `ToolCallCard` 独立呈现任务描述、真实运行态与 Swarm 全量成员；在 `ChatStagePanel` 底部 Dock 上方新增 `SubagentDockStrip.ets`（运行中展示进度与横向快速直达胶囊，全部结束收敛为单行轻量入口，无子代理时不占空间）；在 `PhoneSingleShell` / `SplitBenchShell` 顶栏 `···` 菜单补充单行「子代理」入口。
  - 升级 `SubagentDetailModal.ets`（全量去重子代理切换栏、超长委派指令默认 3 行折叠、打开/切换自动定位最新步骤与结论、解析 `inputRawJson` 工具摘要、剥除 ANSI 序列及 `resultSummary` 回退）；`TasksWorkbenchTab` 支持点按子代理行直达详情浮窗。
- **验证证据**：4 套 Node 单元测试 **143/143 全部通过**（`remote-requests.test.mjs` 47/47、`chat-text-protocol.test.cjs` 15/15、`chat-remote-ux.test.cjs` 37/37、`remote-notifications.test.cjs` 44/44），`git diff --check` 通过；Hvigor 编译打包 Debug HAP 安装至 Mate 90 Pro（API 26）模拟器，直连真实 `kimi v2.4.1` 服务逐图核验通过（截屏归档于 `work/ux-validation/subagent-and-final/`），`hilog` 零 `JsError` 与零 `Material inactive` 告警。
- **1.0.1 (1000001) 双签 Release `.app` 与 AGC 推送状态**：
  - 已将 `AppScope/app.json5` 升级至 `versionName: "1.0.1"` / `versionCode: 1000001`，通过 Hvigor `buildMode=release` 编译输出无 `sourceMaps.map`、`debug: false` 的正式 HAP，经 `hap-sign-tool.jar` 内层 release 签名（`-profileSigned 1 -signCode 1 -permSign 1 -compatibleVersion 23`）+ `ZIP_STORED` 零压缩封装 + 外层 `.app` 二次签名（`-signCode 0`）生成 `products/default/build/default/outputs/default/moontide-1.0.1-signed.app`（3,570,893 bytes，SHA-256 `d15314cfc54905e0b0629d35a0122f20ef089bc009a9022ac1ac728ee0fd4b9b`）。
  - 外层 `.app`（block count 2）与解包后的内层 `default-default.hap`（block count 3，SHA-256 逐字节一致，`profile type: release`，代码签 + 权限签均通过）均已通过 `hap-sign-tool.jar verify-app` 校验。
  - **AGC 邀请测试提交状态（已完成）**：已在华为开发者中心创建 `1.0.1测试版本`（测试时间 `2026-11-27 07:59:03` 至 `2027-02-24 23:59:59`，使用场景 `测试和正式上架`，开启平台推荐加密），勾选外部测试群组并开启测试通知，经用户确认后已提交审核；旧版 `1.0.0` 暂保持在线，待 `1.0.1` 审核通过后自动推送升级。

### 2.13 鸿蒙隐私合规弹窗、内嵌 ArkWeb 登录+扫码、会话秒切与折叠屏零重载、目录浏览建工作区及权限/文案全量修复（2026-11-27）

- **登录体验重构与开发入口下沉（`commons/core_network`、`features/feat_devices`、`features/feat_settings`）**：
  - `RelayOAuthDeviceClient.ets` 新增 `hasCompleteVerificationUri: boolean` 区分完整免输授权链接与裸链接；`RelayWebLoginSheet.ets` 彻底去除冗余 26fp「授权码」主视觉，升级为 **应用内嵌 `ArkWeb` 直接加载 `verification_uri_complete` + 后台原生 OAuth 轮询 + 顶栏「在浏览器打开」兜底**，并补回 **「扫码连接电脑」**（`ScanKit` 扫描官方 `kimi rc` / 桌面端公网设备二维码）。
  - 清理 `RelayWebLoginSheet.ets` 与 `DeviceHallSheet.ets` 中面向普通用户的局域网直连输入、模拟器回退文案与原始凭证粘贴块，统一迁入 `DeveloperOptionsSubpage.ets`「开发联调连接」分组。
- **消除切换会话白屏与折叠屏内外屏切换重载（`features/feat_chat`、`features/feat_devices`、`products/default`）**：
  - 新增 `ChatSessionCache.ets`（20 会话 LRU 快照与滚动位置缓存）、`ComposerSessionDraftStore.ets`（24 会话草稿/文件/引用芯片保活）与 `DevicesSidebarCache.ets`（侧栏零闪空水合与 5s 鲜活期内跳过冗余请求）；将 `ChatStreamController` 提升为跨壳层共享活体单例（`getSharedChatStreamController()` + `acquireUiConsumer/releaseUiConsumer`），折叠屏在 `PhoneSingleShell` / `SplitBenchShell` / `OuterMiniShell` 间切换时保留会话流与草稿、纯 UI 重排不重新加载。
  - `ChatStreamController.attach()` 改为 WS 订阅与 REST 拉取并行，加载期 WS 抢先送达完整 `turns` 帧即刻渲染，命中缓存同步恢复并后台静默刷新；`ChatStagePanel.ets` 移除 `ForEach([attachmentRevision])` 整体重挂并升级高对比度冷骨架与顶部轻同步提示；移除 `DevicesSidebarPanel.openSession()` 中冗余阻塞且泄漏引用计数的 `subscribeSession`。
- **新建会话自由浏览/新建电脑文件夹与可选注册工作区（`commons/core_network`、`features/feat_devices`）**：
  - 全链路补齐 `createHostDirectory`（`POST /api/v1/fs:mkdir`，含 `40001/40409/40411/40919` 错误映射及 Mock 多级虚拟目录与按 `cwd` 建会话）；新增独立 `HostDirectoryPickerPanel.ets` 并在 `NewSessionPanel.ets` / `DevicesSidebarPanel.ets` 接通「浏览电脑文件夹…」「新建文件夹（成功后自动收起键盘）」「同时添加到工作区列表」。
- **侧栏外观直达、应用内反馈、实况窗术语与权限三档修正（`features/feat_devices`、`features/feat_settings`、`features/feat_chat`）**：
  - `SidebarChrome.ets` `SettingsEntryRow` 拆分为左侧「设置」与右侧「月之亮面 · 精致光感 ›」双独立热区，点击后者直达外观与交互子页。
  - `AboutSubpage.ets` 移除上游 `MoonshotAI/kimi-cli/issues` 外链，改造为月引鸿蒙版原生应用内问题反馈面板（分类、描述、脱敏环境附带、一键复制与导出 `.txt` 报告）；`AppearanceSubpage.ets` 统一将「鸿蒙实况窗（灵动岛）」改为「鸿蒙实况窗」。
  - 对照官方 `code-rc.kimi.com` 与 `kimi --help` 修正 `yolo` 与 `auto` 反掉的问题：`manual` = 始终询问、`yolo` = 必要时询问（琥珀色）、`auto` = 完全自动（红色实心盾），同步修正 `ChatComposerModels.ets`、`ComposerSheetPanels.ets`、`ComposerCapsule.ets` 与 `SettingsUiTypes.ets`。
- **首次安装鸿蒙合规隐私协议弹窗与启动前零联网门控（`commons/core_storage`、`commons/core_network`、`features/feat_settings`、`products/default`）**：
  - 新增 `LegalPolicies.ets` 统一维护《用户协议》《隐私政策》（版本 `2026-11-27-v1`）、`PrivacyConsentBridge.ets` 与 `PrivacyConsentModal.ets`；在 `EntryAbility.ets`、`AdaptiveRootShell.ets` 与 `PhoneSingleShell.ets` 建立启动前零联网/零采集门控（未同意前不挂载主壳层、不恢复远端会话、不启动通知/实况窗及智感握姿，并兼容探测 AGC 标准化隐私托管），同时将 `PersistenceV2` 连接放在 `windowStage.loadContent` 回调内确保冷重启持久化生效；`AboutSubpage.ets` 新增「协议与隐私」卡片支持查看全文与二次确认「撤回隐私授权」（清凭证并退出）。
- **验证证据**：
  - 全量 4 套 Node 单元测试 **155/155 全部通过**（含新增 `fs:mkdir`、`hasCompleteVerificationUri`、热切缓存与隐私同意/拒绝/撤回门控用例）；`git diff --check` 通过；全仓静态扫描零「授权码」「灵动岛」「MoonshotAI/kimi-cli」「模拟器无摄像头」。
  - Hvigor Debug HAP 编译打包（至 `CompileArkTS` / `PackageHap` / `PackingCheck`）零错误通过并安装至 API 26 模拟器完成清数据首次启动零联网实测、冷重启免重弹实测、内嵌 `ArkWeb` 授权页渲染、侧栏外观直达、实况窗文案、应用内反馈与协议撤回、开发者选项联调工具、新建会话目录浏览与新建文件夹自动收起、以及权限三档对齐实测（截屏归档于 `work/ux-validation/wave-final/`），`hilog` 零 `JsError` / 零 `Material inactive` / 零崩溃。
  - **Pura X Max 折叠屏模拟器实测与跨壳层生命周期修复（2026-11-27 续）**：
    - 切换至本机 `Pura X Max`（API 26，`widefold`，外屏 `1264×1848` / 展开内屏 `2584×1828`）实测 `SplitBenchShell` ↔ `PhoneSingleShell` 展开/折叠热切换，捕获到 ArkUI 条件分支切换时「先挂载新壳层 `aboutToAppear()`、再销毁旧壳层 `aboutToDisappear()`」的反序生命周期竞态（导致输入草稿折叠瞬间丢失，且旧壳层卸载可能反写/删掉草稿与滚动位置）。
    - 已在 `ComposerSessionDraftStore.ets` 与 `ComposerCapsule.ets` 新增 `ownerId` 拥有者令牌并将文本、文件、引用与备注变动实时同步至草稿库；同步在 `ChatStreamController.ets` 与 `ChatStagePanel.ets` 为 UI 消费端增加活跃令牌并实时同步滚动状态，彻底防止旧壳层 `aboutToDisappear()` 覆写状态或误删暂存上传。
    - 补齐 2 条跨壳层反序移交单测后，全量 4 套 Node 单元测试 **157/157 全部通过**；在 `Pura X Max` 复测「展开输入草稿 → 折叠外屏保活 → 外屏继续编辑 → 展开双栏保活 → 再折叠保活」、带工作区 `bindSheet` 直接展开无缝收敛、侧栏外观直达、`:btw` 四周留边悬浮窗以及双形态浅色/深色（`work/ux-validation/foldable-pura-x-max/`），`hilog` 零 `JsError` / 零 `Material inactive` / 零崩溃。
  - **1.0.2 (1000002) Release 双签构建与华为 AGC 邀请测试推送（已完成）**：
    - 已将 `AppScope/app.json5` 升级至 `versionName: "1.0.2"` / `versionCode: 1000002`，通过 Release 编译与内/外层双签生成 `products/default/build/default/outputs/default/moontide-1.0.2-signed.app`（`3,828,633 bytes`，SHA-256 `ece72c1cc4a4367e6a6dd8df8df3df5120206daad69595253a5899127d358f17`，外层 `.app` 与字节级一致的内层 `default-default.hap` 均通过 `hap-sign-tool.jar verify-app`、`codesign`、`permission sign` 与 `app_gallery` Release 证书校验）。
    - 已在华为开发者中心创建 `1.0.2测试版本`（邀请测试，周期 `2026-11-27 11:14:16` 至 `2027-02-24 23:59:59`，使用场景 `测试和正式上架`，开启平台推荐加密），上传 `moontide-1.0.2-signed.app` 并通过合法性校验（「已达标」），勾选外部测试群组并开启测试通知，已正式提交审核。
  - **未覆盖实测边界**：本机模拟器无物理摄像头，真机 `ScanKit` 扫码配对仍需真机实扫复核。

### 2.14 Kimi Code 1.5.0（Server 2.8.x）全量对齐、实验室与 Smart UI 预览、体验缺陷闭环及 1.0.3 Release 双签（2026-11-28）

- **底层协议、前向兼容护栏与 Smart UI 契约（`commons/core_network`、`commons/core_design`、`commons/core_storage`）**：
  - 根治全仓空请求体 `POST` HTTP 415（`RcpClient` 统一补发 `{}` 与 `Content-Type: application/json`），修复 `:btw` 启动与 `closeAgent` 关闭链路，并为 `startSideChatBtw` / `closeAgent` 绑定原始 `(mode, region, deviceId, hostId, accountId)` 关闭句柄（64 条上限淘汰）防止切电脑误关与跨账号越权。
  - `updateConfig` 补齐 Server 2.8 全部配置字段（`experimental`、`telemetry`、`feedback`、`secondary_model`、`default_permission_mode`、`title_generation`），按宿主机队列串行化并在入队与发包前校验目标代次防切电脑串写，写回 `experimental.prompt_prediction` 后即时同步能力位与 `hostMeta`（且不误覆无关配置写入）。
  - 接入 1.5.0 实验室与扩展接口：`:predict-prompt` / `:cancel-prompt-prediction`、`/context/summary` / `/context/items` / `/context/items/{id}`、`PUT /mcp/servers/{name}`、`POST /fs:grep`、`POST /hosts:copy-providers`、`/plugins` 与 `/plugins/marketplace` 增删启停。
  - 落地协议前向兼容 3 条护栏：主版本号升级提示、未知 `TurnItem`/`tool_call.display` 统一只读 `SmartUiPayload` 兜底、未知及缺失关键载荷的 `approval`/`question` 判定 `isSupported = false` 分流只读兜底并阻断审批与通知直批。
  - 新增 `HapticFeedback.ets` 落地鸿蒙分级触感反馈（选做 C）；`BreakpointObserver` 引入 `isFloatingWindow` 护栏避免小窗误切 `outer_mini`；修复 `MockRemoteDataSource` 引用电脑文件不再生成 `[附件: undefined]` 并保留媒体附件与有效 PNG 字节。
- **前端交互、实验室、设置补齐、Smart UI 沙箱与专项缺陷闭环（`features/*`、`products/default`）**：
  - **实验室 4 项与设置全量补齐**：新增 `LabsSubpage.ets`（电脑端 `notify_user` / `prompt_prediction` 实时写入与本机端上下文逐条查看 / `@session` 开关）与 `PluginsSubpage.ets`（已安装/插件市场管理）；设置中心按「这台手机 / 受控电脑本机」重组，补齐四档应用内字号预览缩放、运行中发送默认行为、辅助模型、遥测/反馈开关、MCP 逐行 `TextArea` 无损参数编辑及 SSH 一键同步供应商。
  - **对话体验与工作区**：`ChatSessionInfoRoutePage` 接入上下文占比条、角色筛选、工具定义折叠与分页逐条明细（重入检查先于递增请求序号）；`ComposerCapsule` 落地下一句提示词预测一键「填入」（关闭开关即时撤销在途预测）、`@session` 选择器与引用/文件/图片逐条「独立备注」；`FilesWorkbenchTab` 接入代码全文 `grep`；修复展开态开关工作区防对话底边顶跑。
  - **Smart UI 离线沙箱（`SmartUiSandboxSheet.ets`）**：HTML/SVG 禁用脚本并强制 `script-src 'none'`，Mermaid 仅运行内置离线渲染器并用函数式替换注入图源（免疫 `$'` 模板展开），统一启用 `blockNetwork(true)` 与单次 `loadData` 导航闸门。
  - **三项用户反馈缺陷实测闭环**：① **图片全屏预览左右侧滑返回**：将 `ContextImageGalleryModal` 迁移至 `bindContentCover` 并将冲突的 `.bindSheet` 拆至内层 `Column`（根治 HarmonyOS 7 API 26 同节点模态槽位 9ms 闪退），实测左右侧边缘滑返均回到原会话不退桌面；② **已完成/已归档会话残留「执行中」**：`DevicesSidebarModels.resolveActivityLabel` 归档归零，`DevicesSidebarPanel` 引入全局 WS 修订号仲裁防止迟到 REST 覆盖实时 `turn.ended` 并为归档拉取分配独立 `archivedSeq`；③ **小窗模式颜色色调与顶栏适配**：`EntryAbility` 忽略未声明颜色模式的浮窗配置变更并同步窗体背景与装饰栏按钮色调，顶栏避让浮窗标题条。
- **验证证据**：
  - **单元测试**：4 套 Node 测试 **181/181 全部通过**（`remote-requests` 63/63、`remote-notifications` 49/49、`chat-remote-ux` 52/52、`chat-text-protocol` 17/17）；`git diff --check HEAD` 通过；全仓零 V1 装饰器、零 `any/unknown/Object`、零跨 `features` 横向 import。
  - **独立审查**：Stage 1 底层审查 + Stage 2 独立审查（8 项阻断 + 2 项非阻断全部修复）+ GLM-5.3 Flash 增量复审出具「**通过（0 阻断项）**」，并吸收其两项非阻断建议（Mermaid `$'` 函数式替换与 `:btw` 64 句柄淘汰单测）。
  - **API 26 `Pura X Max` 折叠屏模拟器实测**（截图归档于 `work/v103-verify/`）：实测通过展开双栏深/浅色、折叠外屏深/浅色、展开态开关工作区底边像素级锚定不动、`:btw` 四周留边悬浮窗、侧栏已完成页签零「执行中」残留、设置中心/外观字号/实验室/插件/MCP 逐行编辑、上下文逐条查看、`@session` 与独立备注、下一句提示词预测一键填入、小窗模式纯黑碳色调与顶栏避让、以及图片全屏 `1 / 1` 打开后左/右侧滑返回均回到原会话，`hilog` 零 `JsError` / 零 `Material inactive` / 零崩溃。
  - **`1.0.3 (1000003)` Release 双签构建与验签**：产物 `products/default/build/default/outputs/default/moontide-1.0.3-signed.app`（`4,353,298 bytes`，SHA-256 `36eba4d3ee012de1328d31c12585c57f008534a767e673285528a3c2fdd98828`），内层 `default-default.hap`（`4,337,787 bytes`，SHA-256 `523224246ab4b0d30874a858262e35321591b9e2527a757eb475363667e992ba`）字节级一致，内外层双签均通过 `hap-sign-tool.jar verify-app`（`codesign`、`permission sign`、`app_gallery` Release 证书），`buildMode=release`、`debug=false`、无 `sourceMaps.map`。
  - **未覆盖实测边界**：真机物理摄像头 `ScanKit` 扫码配对、真机物理震动马达手感与公网真实 `kimi rc 1.5.0` 宿主长链路端到端联调仍待真机实测复核。

### 2.15 1.0.4 候选版（Kimi Code Desktop 1.5.1 对照）

#### D1–D7 决策

| 决策 | 结果 |
| :--- | :--- |
| D1 基线 | `1.0.3 (1000003)` 已在本地 `main` 提交为 `553c010`。从该点建立 `release/1.0.4`，本机签名配置留在本地。 |
| D2 发布版本 | 跳过 `1.0.3` 的 AGC 邀请测试，直接准备 `1.0.4 (1000004)`。 |
| D3 工作区 | 顺序为「任务 / 文件 / 改动」，默认任务，按会话恢复上次页签。任务同步中与确认无任务分开呈现。 |
| D4 子代理模型 | 设置项名称为「子代理默认模型」，只提供模型池内选择。写入前重新读取电脑配置，更新 `secondary_model.default_model` 并保留最新模型池。 |
| D5 实况窗 | AGC 权益检查和实况窗实体真机验收独立安排。此版保留模板，交付诊断与通知保底。 |
| D6 验收环境 | 使用 API 26 模拟器接真实电脑验收已覆盖场景。当前只有模拟器在线，真机项待复测。无 SSH 主机，SSH 仅验证单测与协议回放。 |
| D7 AGC | 最终合入提交先等用户确认。AGC 邀请测试推送另行确认，或由用户在 DevEco Studio 执行 Upload。 |

#### 阶段、合并与交付文件

下表列出各阶段的合并节点及主要文件。基线到业务合并共 78 个文件，完整清单可用 `git diff --name-only 553c010..0b92a03` 查看。S 阶段另涉及四个文件。

| 阶段与 mission | 合并点与文件 | 交付内容 |
| :--- | :--- | :--- |
| P0 基线与复现 | `553c010`，`work/v104-p0/` | 4 套 Node `181/181`。留存侧聊引导消失、Bash 只读展示、模型选择弹层关闭过程及冷启动监听失败证据。 |
| P1 契约（M19） | `b08dff3`，`IRemoteDataSource.ets`、`SettingsAndCatalogModels.ets`、`InteractionAndTaskModels.ets`、`WorkspaceFocusStore.ets`、`SearchableGroupedList.ets`、`p1-contracts.test.mjs` | 冻结五态、思考档位、通道就绪度、分页、侧聊可见消息及会话页签契约。抽取跨模块共用的分组搜索列表。 |
| B1 每主机实时通道（M21） | `a6e2fef`，`RouteBuilder.ets`、`RcSocketEngine.ets`、`LiveRemoteDataSource.ets`、`WsProtocolFrames.ets` | SSH 和主宿主机通道独立连接与重连，按主机校验来源、订阅与写操作。 |
| B2 侧聊、模型与工具（M23） | `f1102d2`，`LiveRemoteDataSource.ets`、`LiveConversationMappers.ets`、`LiveRequestEncoders.ets`、`SmartUiModels.ets` | 原目标关闭与待关闭对账、侧聊系统项解码、具体思考档位保真、子代理模型池读改写与实时/历史工具样式归一。 |
| B3 任务、列表与预览（M24） | `7c51bef`，`LiveRemoteDataSource.ets`、`LiveAuthAndWorkspaceMappers.ets`、`RcSocketEngine.ets`、`RcpClient.ets`、`TaskOutputCursor.ets`、`LiveWsDecoder.ets` | 五态首屏与连接代次监听确认，UTF-8 字节游标和有界任务尾部，会话增量分页去重，Range 预览与旧宿主回退。 |
| B4 密集演示数据（M22） | `18bc786`，`MockSeedData.ets`、`MockRemoteDataSource.ets`、`MockDebugScenario.ets`、`mock-seed-data.test.mjs` | 模型、工作区、会话第二页及原生工具样本，慢同步的有任务与空任务分支。 |
| B5 通知及实况窗（M20、M29–M31） | `6da5963`、`fb780fe`、`0b92a03`，`RemoteNotificationCoordinator.ets`、`remote-notifications.test.cjs` | 拆分注册、脱敏诊断与通知保底。M29 定位 ArkUI `130002` 回调约束，M30 验证稳定回调，M31 改为 ArkTS 支持的命名实例回调，注册与清理复用同一引用。 |
| U1 对话、工作区与壳层（M25） | `2b1a3bc`，`feat_chat` 输入、审批和工具组件，`SideChatBtwModal.ets`、`WorkspaceWorkbenchPanel.ets`、`TasksWorkbenchTab.ets`、`PhoneSingleShell.ets`、`SplitBenchShell.ets`、`OuterMiniShell.ets` | 侧聊引导保留至首问、工作区默认任务及入口路由、任务五态、主机写门控、原生工具详情、七档思考、热区和工作区空态入口。 |
| U2 设置与侧栏（M26） | `04b8233`，`ModelSelectionSubpage.ets`、`NewSessionDefaultsSubpage.ets`、`ExtensionsSubpage.ets`、`PluginsSubpage.ets`、`WorkspaceSortSheet.ets`、`DevicesSidebarPanel.ets`、`DeviceHallSheet.ets`、`HostDirectoryPickerPanel.ets`、`Index.ets` | 模型二级选择、分组搜索、拖拽排序、分页、设备及目录筛选、弹层收尾与侧滑逐级返回。 |
| R 独立审查、V 整体验收 | 业务合并点 `0b92a03`，证据见下 | 各代码 mission 独立审查后合入。U1/U2 合并后 GLM-5.3 Flash 复核 20 余张界面过程帧，结论 `clean`，无 P1/P2 体验阻断。M30 与 M31 的 GLM 审查均为 `clean`。 |
| S 发布（M27、M28） | `118c7a7` 及收口提交（`hvigorfile.ts`、`AGENTS.md`、`PROGRESS.md`） | M27 完成发布流程调查；`118c7a7` 已快进合入 `release/1.0.4`（协议基线 1.5.1、页签顺序及 `1.0.4 / 1000004` 版本）；已完成 `hvigorfile.ts` 仓库外加密签名自动注入，干净 `hvigorw assembleApp` 正式签出 `1.0.4` Release `.app` 与 `.hap` 并通过 `verify-app`。 |

#### 验证证据

- **P0 对照**：主工作区 `work/v104-p0/` 的 `btw-initial.jpeg`、`btw-after-2s.jpeg`、`bash-readonly.jpeg`、`secondary-close-frame0.jpeg`、`secondary-close-frame1.jpeg` 记录原始行为。`cold-start-hilog.txt` 记录 `observe notification settings failed`。
- **界面回归**：主工作区 `work/v104-u1/`（由 U1 工作树归档）留存侧聊引导与首问、Bash/Todo/Skill 工具详情、文件与 Diff 卡跳转、页签按会话恢复、`medium`/`xhigh`、慢任务同步和明确空任务、API 26 折叠窄屏及展开态深浅色的过程帧。主工作区 `work/v104-u2/` 留存两个模型选择无白板及保存回显、分级返回、项目跨行拖拽、会话第二页及后续页、目录和设备搜索。Pura X Max 约 `459/460×672 vp` 窄屏使用底部半模态。GLM 体验审查针对 `release/1.0.4` 的 U1/U2 交付。
- **最终合并 Debug 包**：`work/v104-verify/final-252-node.log` 为 8 套 Node `252/252`，`final-252-hap.log` 构建通过，另有干净构建 `final-debug-hap.log`。最终五处 `arkts-no-func-bind` 和协调器相关警告已消除，工具链仍有既有 API 兼容及异常处理警告。
- **API 26 最终包运行**：主会话在 Pura X Max 模拟器安装最终合并 HAP，PID `22515` 冷启动并执行 Home → App 前后台往返。`work/v104-verify/02-final-cold-live.jpeg`、`03-final-foreground-live.jpeg` 为截图。`final-cold-hilog.txt`、`final-foreground-hilog.txt`、`final-live-regression-hilog.txt` 无监听失败、`130002`、JS 崩溃及 `Material inactive`。M31 另在 `work/v104-b5-arkts/`（由 `wt-31` 归档）留存五组监听各注册一次及前后台、偏好、目标切换的正向回调证据。
- **真实电脑侧聊**：同一模拟器用真实电脑会话打开侧聊。`work/v104-verify/06-live-btw-after-3s.jpeg` 显示 3 秒后仍有引导，`07-live-btw-first-question.jpeg` 记录首问，`09-live-btw-answer-later.jpeg` 显示「只读答复」与短流式正文，`11-live-btw-closed.jpeg` 记录关闭后回到主会话。`live-btw-later-hilog.txt` 和最终运行日志无上述错误。
- **S 阶段 Release 预检**：在 `0b92a03` 业务合并点加 `1.0.4` 版本设置，重跑 8 套 Node `252/252`。执行 `hvigorw clean --no-daemon`、`ohpm install --all`、`hvigorw --mode module -p product=default -p buildMode=release assembleHap --no-daemon`，Release 构建 `89/89` 任务均执行并成功。预检日志归档于 `work/v104-release/`（原无签名产物 `default-default-unsigned.hap` 体积 `4,489,818 bytes`，SHA-256 `9272009bc48a46ebf3c73841f7aa81b68d37907b383724bc73eba065d7f1edb6`，已由正式签名构建替代；16 个阶段遗留工作树已清理，`.tower/comms/` 与 `feat/*` 分支保留为审计历史）。正式签名产物字节数与 SHA-256 见 §1 与下方。

#### 签名状态与待实测项

- **干净仓库 Release 正式构建与验签通过**：在 `build-profile.json5` 保持 `"signingConfigs": []` 干净状态下，经 `hvigorfile.ts` 自动注入本机仓库外 DevEco 官方加密配置（`~/.ohos/moontide-signing/hvigor-signing-configs.json`，配套重建后的 `~/.ohos/moontide-signing/material`），执行 `hvigorw clean --no-daemon` 与 `hvigorw --mode project -p product=default -p buildMode=release assembleApp --no-daemon` 一次成功：
  - **AGC 上架包 `.app`**：`build/outputs/default/kimi-code-harmony-default-signed.app`（`1,919,789 bytes`，SHA-256 `7caf2f775e9060c5e8c57a6d92591a8a0d32731dda2f94511fed91e674358da5`），`unzip -tq` 通过，`hap-sign-tool.jar verify-app` 输出 `Find Hap Signing Block success, version: 3, block count: 2`、Release 证书（`Validity: 2026-11-26 08:52:04 ~ 2029-11-26 08:52:04`）、`Digest verify result: true, DigestAlgorithm: SHA-256`、`verify-app success`；包内 `pack.info` 与内层 `default-default.hap` 的 `module.json` 确认 `com.moontide.remote`、`1.0.4 / 1000004`、`debug=false`、`buildMode=release`、`minAPIVersion=60100023`、`targetAPIVersion=260000026`、`ohos.arkui.UIMaterial.state=enable` 且无 `sourceMaps.map`。
  - **同批已签 Release `.hap`**：`products/default/build/default/outputs/default/default-default-signed.hap`（`4,564,540 bytes`，SHA-256 `fcd4fe06131147e6d8c773c5b98335d5876fb590a61ab70ec292dad550ad9a00`），`unzip -tq` 通过、含 `ets/modules.abc` 且无 `sourceMaps.map`，`hap-sign-tool.jar verify-app` 输出 `Find Hap Signing Block success, version: 3, block count: 3`、`profile type is: release`、`verify codesign success`、Release 证书、`Digest verify result: true, DigestAlgorithm: SHA-256`、`verify permission sign success.`、`verify-app success`。
- **后续发版收尾**：本次 `hvigorfile.ts`、`AGENTS.md`、`PROGRESS.md` 收口改动已提交至 `release/1.0.4`；按 D7 及用户最新指示，上传 `build/outputs/default/kimi-code-harmony-default-signed.app` 至 AGC 邀请测试暂缓，待用户另行确认后执行。
- 真机通知与锁屏审批、HDS 光学效果、物理扫码和震动、AGC 实况窗权益及实体呈现、HarmonyOS 6.1/API 23 降级和 `326×326 vp` 的 `OuterMiniShell` 未实测。`459/460×672 vp` 的窄屏证据对应 Pura X Max 底部半模态。
- 无 SSH 主机，B1/B3 的跨主机通道与重连、停止和审批分派有 Node、FakeSocket 与 HTTP 回放证据。真实 SSH 双宿主并发运行仍待实测。侧聊创建或关闭途中切设备、手机保存模型配置与桌面并发一致性也仅有协议回放。未登录空态的设备大厅按钮尚未实测。
- 应用进程结束后接收新审批等远端事件需要新增独立的远端推送链路，留作后续项，不属于 `1.0.4`。

---

## 3. 已锁定的关键架构与协议结论（Phase 1–5 演进定稿）

1. **2.7 主栈 + 2.4 实时兼容双层策略**：客户端以 `2.7.2`（`kimi_agent_protocol_version: "1.0.0"`）为主协议基线，同时在 `commons/core_network` 内完整兼容 `kimi v2.4.x`（`legacy_2_4`：`server_hello`/`client_hello` 握手、`subscribe` 细粒度事件流、`/transcript` + `/status` 水合、`prompts:steer` 降级），上层 `features/*` 共享统一状态模型。
2. **公网原生 OAuth 鉴权与二进制流 Cookie 约束**：
   - 公网账号登录底层采用原生 OAuth Device Authorization（`POST /api/oauth/device_authorization` + 轮询 `/api/oauth/token` + `POST /auth/exchange` 提取 `Set-Cookie` 中的 `code-rc-session` 存入 `AssetStoreKit`），交互层通过应用内嵌 `ArkWeb` 直接加载 `verification_uri_complete` 完成确认（顶栏保留「在浏览器打开」兜底，不暴露「授权码」也不依赖 WebView 抓 Cookie），并支持扫码识别官方公网设备二维码；局域网直连与手动令牌/Cookie 粘贴统一收纳于开发者选项。
   - 公网 WS 握手 `wss://code-rc.kimi.com/devices/{deviceId}/api/v1/ws` **严禁携带 subprotocol**，纯靠 Cookie 鉴权；除 `pong` 外上行命令必带 `request_id`（缺省触发 `1008` 断开）；10s `ping` / 20s 服务端超时 / 25s 客户端重连。
   - 公网下全部二进制下载与导出接口（`GET /files/{id}`、`GET /sessions/{id}/fs/{path}:download`、`GET /fs:content`、`GET /sessions/{id}/media/{id}`、`POST /sessions/{id}/export`）必须携带 `Cookie: code-rc-session`；鸿蒙 `Image(url)` 不能免 Cookie 直连，须经 `RcpClient` 带 Cookie 下载字节流或落盘沙箱缓存后再预览。
3. **三层路由与 SSH 代理透传**：中转层（裸 JSON）+ 单机透传层（`/devices/{deviceId}/api/v1/...`）+ SSH 代理层（`/devices/{deviceId}/api/v1/hosts/{hostId}/proxy/...`）；`IRemoteDataSource` 已固化 `selectTarget(deviceId, hostId?)` 及各单机方法可选 `hostId?: string`，Phase 4 接入 SSH 远端会话无需变更接口签名。
4. **严格 ArkTS + HarmonyOS 状态管理 V2 约束**：
   - 所有 `.ets` 契约文件已执行静态扫描，确保零 `any` / `unknown` / `Object` / `{}` / 索引签名 / 交叉类型；动态 JSON 负载统一采用「已知结构强类型化 + `*RawJson?: string` 兜底」。
   - `@ObservedV2` 与 `@Trace` 使用 ArkUI V2 全局装饰器，无多余错误 import。
5. **内置浏览器与交互式 PTY 终端能力降级**：
   - `taskOutputStream = 'available'`：远程终端基于真实 WS `task.watch` / `task.output` / `task.stop` / `task.background` 实时呈现日志流并支持快捷指令。
   - `interactiveTerminal` 与 `remoteBrowser` 在公网真实连接下为 `'unsupported_remote'`，演示模式为 `'demo_only'`，确保真机演示完整且真实连接无死接口。

---

## 4. 后续测试会话回归清单与低优先级待办

1. **真实线上与真机整包回归（优先）**：
   - **模型整轮回复底栏（M17）**：在包含子代理唤醒/多工具步骤的真实远端会话中验证整轮回复仅末尾一条非空助手正文出现复制与分叉；验证底栏复制为整轮正文、长按单段复制为该段，以及流式新回合接入时旧底栏即时隐藏。
   - **手机原生上传全链路（M17 + M16）**：在真机测试「相册图片 / 视频」（`PhotoViewPicker`，含原图多选）与「手机本地文件」（`DocumentViewPicker`，含中文文件名、PDF/日志），确认真实字节送达远端会话、图片/视频以 `image`/`video` 媒体块被模型识别、纯附件可发送且移除 chip 清理远端暂存。
   - **排队消息取消/编辑/插队（M17 + M16）**：在运行中连续发送多条排队消息，验证取消（`×`）、编辑回填（含附件/引用且不覆盖已有草稿）、运行中插队（`POST /steer`）、正常完成自动逐条发送、主动中止/失败保留草稿供手动发送，以及电脑端提交的远端排队项仅展示「远端排队」与可用「插队」。
   - **系统通知、直批与 API 26 实况窗（M14 + M16 + 集成修复）**：在真机验证后台任务完成/提问/审批通知、通知栏直接批准/拒绝、冷/热启动点击跳转目标会话与 SSH 主机、API 26 实况窗胶囊与权限降级、单台 SSH 主机 504 不误报主宿主机休眠，以及边缘微流光仅在有运行中会话时亮起。
   - **性能与跨形态补测（M1–M13）**：真实大目录（50+ Skills/模型、300+ 行 Diff）与流式跟底帧率；深色模式、`326×326` 外屏、大折叠展开双栏、平板 `>= 1200vp` 三栏、物理智感握姿及真机 HDS 光学效果。
2. **已知低优先级后续项（非阻断）**：
   - （已核实闭环）`DeviceDetailRoutePage.ets` 两处短列表已迁为 `Repeat(...).key(item => item.id)`，全仓无 `trustRevision`；`RenameInputSheet` 已将按钮置顶并包裹 `Scroll()` 且于 r5 补齐底边安全区留白；后台多会话集中完成通知限流聚合已于 r5 落地。
   - 模拟器抽屉缩放态下侧栏搜索 `TextInput` 需在真机复核触控热区是否与视觉边框完全一致；`FeedbackSubpage.ets:133` 诊断报告文件名保留 ASCII `moontide-diagnostics-YYYYMMDD.txt` 以保证跨平台传输无编码问题。
3. **Phase 5 余项**：跨端接力（`Continuation`）仍待后续规划；分级触感反馈（`HapticFeedback.ets`）与电脑文件真实下载落盘均已落地，真机震动手感与 `ScanKit` 扫码待真机复核。
4. **永久保留策略**：`MockRemoteDataSource` 与内置「示例演示电脑（Demo MacBook Pro）」永久保留（通过设置页隐藏入口按需切换），保障无配对演示体验与华为应用市场审核。
5. **1.0.5 (1000005) 全阶段执行收口（2026-11-29，已合入 `main` 并打标签 `v1.0.5`）**：
   - **执行依据与分支**：按 `work/v105-plan/PLAN-1.0.5.md`（决策 D1–D16、阶段 P0 → B → U → R → V → S）在 `release/1.0.5`（切自 `main` 的 `1.0.4` 提交 `c0e3616`）全量落地；`1.0.4 (1000004)` 候选包冻结留档未触碰。
   - **P0 实证与走查结论（已全部闭环）**：
     - **P0-1 折叠屏半屏实证**（`work/v105-p0/fold/REPORT.md`）：Pura X Max 模拟器 13 张内屏过渡帧中 7 张复现右侧露出壁纸；根因确认为 `EntryAbility.ets` `newSize` 回退因 `syncWindowMetrics` 吞异常从未生效，且缺乏折展状态监听与稳定重检。
     - **P0-2 侧边提问报文实证**（`work/v105-p0/btw/REPORT.md`、`LIVE-CAPTURE.md`）：桌面端 1.5.1 仅隐藏 `fork_boundary` 不截断父历史；真实电脑连接复现停顿——`item.started`（7 字符 `1. 1.0.`）经 71 条 `item.delta` 完整增至 473 字符，但 `SideChatBtwModal` 按值传参的 `@BuilderParam renderMarkdown(text, isDark)` 导致 ArkUI 布局树永久冻结在 7 字符快照，完全排除远端中断与丢帧。
     - **P0-3 双壳层残影基线**（`work/v105-ux/ghosting/REPORT.md`）：208 帧连拍确认手机壳层实底 `HdsNavDestination` 无残影；大屏透明 `modalStack` 原地替换复现重度双页文字叠影（`G08/f03`、`G09/f03`）与居中叠弹窗（`G11/f04`）。
     - **P0-4 整体 UI 走查与分拣**（`work/v105-ux/UX-AUDIT.md`、`SCREENED-ALLOCATION.md`）：81 张双形态深浅色截图中，高优/低成本本轮页面项（`C-01`/`C-02`/`C-05`/`C-07`/`B-03`/`B-04`/`W-02` 截断/`W-03`/`W-04`/`A-04`/`L-03`/`S-05`/`S-06` 及对应页 `A-03`）已全部并入 U1–U3 并验收闭环。
   - **已审查合并清单（6 个 mission 均通过 GLM 独立代码审查后合入 `release/1.0.5`）**：
     - `7b0cb19`（**B2**）：`EntryAbility` 立即应用 `windowSizeChange` 像素并监听折展状态防抖重检与主题重同步（+7 单测）。
     - `e38c4c3`（**B1**）：`commons` 底座——`fork_boundary` 截断历史、侧聊草稿隔离与状态圆点存储、分级全局字号缩放（顶栏/按钮封顶 1.10x）、`AppEndpoints` 线上预留（备案期默认全关闭）、新隐私协议版本 `2026-11-29-v2` 与无隶属法律文案、旧偏好归一化（常驻上下文用量/引用会话、光感跟随系统）、最近 5 个 Skills 与「已完成」分组偏好（+15 单测）。
     - `07d9364`（**U2a**）：纯展示 `QuotaUsageCard` 下沉至 `commons/core_design` 供侧栏与账号页共用（+1 单测）。
     - `fe7dce7`（**U2b**）：侧栏「已完成」默认按项目折叠并支持切换「按时间」吸顶分组、分级字号全覆盖、A-04 友好主机名回填消除 UUID、去掉设置入口光感后缀与精简搜索占位符（+4 单测）。
     - `2889601`（**U3**）：品牌统一「月引」与无隶属合规声明、设置首页平铺「外观与阅读」「对话习惯」「关于与反馈」、删除桌面级运维子页（实验室/插件市场/Hooks/Skills 目录/WebBridge/Computer Use/浏览器操控/MCP 表单）仅保留默认折叠纯开关 MCP 列表、隐藏实况窗入口保留底层实现、账号页去重并复用 `QuotaUsageCard`、设备与 SSH 去重、大屏设置窗改用标准 `Navigation` + 实底 `NavDestination` 彻底消除残影与弹窗叠弹窗、S-06 配置快照直出防骨架闪切（+7 单测）。
     - `5a6b61b`（**U1**）：彻底修复 `:btw` 按值传参冻结（改用 `RichMarkdownContent` 响应式渲染）、`fork_boundary` 历史截断、侧聊思考默认折叠与工具文案修正、关闭浮窗暂存与后台续流圆点状态指示、新增「新建提问」与切会话/切设备/退登/退应用自动 `:close`；输入 `/` 轻量 Skills 联想浮层（支持 50+ Skills 过滤高亮不清空输入）与 `+` 面板 Skills 搜索/最近置顶；消息底栏外露「复制 + 侧边提问 + ···」；修复围栏中文换行 `C-01`、展开态浅色 `+` 透底 `C-02`、宽屏文件选择器居中 `C-05` 及工作区 Diff 双分段 `全部改动 / 本轮改动`（+14 单测，新增 `u1-slash-and-sidechat.test.cjs`）。
   - **V / R / S 阶段验收与收口**：
     - **全仓单测**：9 套 Node 测试 **300/300** 通过（较 `1.0.4` 的 252 项净增 +48 项：`p1-contracts` +16、`u1-slash-and-sidechat` +14、`u2-sidebar-pagination` +4、`u2-settings-models` +7、`remote-notifications` +7；无删除既有测试）。
     - **模拟器全量实测（V）**：基于 Pura X Max API 26 模拟器（`127.0.0.1:5555`）+ 真实 Mac 宿主机，过程帧与截图全部归档于 `work/v105-verify/`；验证覆盖隐私升版重弹、12/12 连续折展零半屏、真实电脑 `:btw` 完整流式 400+ 字与后台续流/圆点/新建/切会话关闭、`/` 50+ Skills 与 `+` 面板、侧栏已完成双视角与友好主机名、设置全页与合规、双壳层 G02–G12 过程帧零残影零叠弹窗、特大字号（1.24x）与深色模式；全量 `hilog` 审计（`work/v105-verify/final_hilog_audit.txt`）零 JS 崩溃、零 `Material inactive: out of scope` 告警。V 阶段顺带修复两处界面打磨（关于页分层图标 `getDrawableDescriptor` 解码并去弃用分支；字号三行预览去除内部重构文案）。
     - **整体使用体验审查（R）**：GLM-5.3 Flash 交叉核对 15 张拼图、14 处高清裁剪与源码，结论 **`clean`**（0 阻断项）。
     - **S 阶段版本、文档与 Release 验签**：版本号升至 `1.0.5 / 1000005`、`AGENTS.md` 同步 8 处条款、干净 Release 构建与验签通过（产物详情见 §1）。
   - **1.0.5 未实测 / 限制说明**：
     - 真实电脑 `:btw` 实测中远端模型本轮未返回独立 `reasoning` 块，侧聊思考块「默认折叠 + 点击展开」目前仅通过单测覆盖，待真机使用带思考块模型实测复核。
     - V 阶段关于页截图拍摄于 S 阶段升版本号前，截图中版本号显示 `v1.0.4`（S 阶段已通过 `pack.info` / `module.json` 验明最终包为 `1.0.5 / 1000005`）；关于页随后清理 3 行不可达弃用分支后已重跑全部 300 项单测与 Release 干净构建，未再重刷模拟器截屏。
     - 华为 `assembleApp` 默认外层 `.app` 签名、包内嵌入 `default-default.hap` 未附带内嵌签名块（同批独立 `default-default-signed.hap` 已通过完整三块签名校验）；若需 `*-all-signed.app` 需另行确认是否开启 `packOptions.appWithSignedPkg`。
   - **留到以后的事项清单（不进 1.0.5）**：
     - **折叠屏滚动位置保持**：折叠态上滑聊天列表后展开切至 `SplitBenchShell` 会重置滚动到底部（V 阶段实测确认，规划第四节明确延后）。
     - **备案后线上服务接入**：域名备案生效后在 `AppEndpoints` 填入正式 `https://<moontide-domain>/privacy`、`/terms` 与 `/api/v1/feedback` 接口（启用反馈页「提交」主按钮与外链跳转）。
     - **AGC 实况窗权益放开**：AGC 实况窗能力获批后恢复显示设置页实况窗开关（底层 `LiveViewBridge.ets` 与存储键已保留）。
     - **P0-4 UI 走查延后项**：`C-06`（折叠态顶栏 HDS 模糊对比度微调与分支胶囊尾部保留截断）、`L-04`（折叠态从侧栏进设置时是否自动关闭 `drawerOpen`）、`W-01/W-02`（窄屏工作区未选文件时自动撑满列表、合并「文件」页签双层顶部工具条）、`S-07`（首次启动 `PrivacyConsentModal.ets` 接分级字号与原生返回图标）、`A-03`（未动页面如 `UserMessageCard` 零散 Unicode 字符替换）、侧栏快捷区改版。
     - **GLM R 审查非阻断体验建议**：① 账号与额度页重置时间目前展示原始 ISO 字符串（如 `重置 2026-11-29T02:01:14Z`），后续格式化为本地可读时间；② `FeedbackSubpage.ets:133` 导出的诊断报告文件名 `moontide-diagnostics-*.txt` 后续统一为与品牌「月引」一致的命名。
     - **物理真机硬件项**：真机 HDS 光学效果、物理智感握姿、分级震动手感、`ScanKit` 扫码、通知直批、外屏 `326×326` 与平板 `>= 1200vp` 三栏真机复核（另见上方 §4 第 1–3 项）。

9. **1.0.6 使用体验与后端接入修复（2026-12-02，r4 冻结候选包，396/396 通过，DeepSeek 终审 `clean`）**
   - 围绕用户反馈的「偶发中途文本触发完成通知」「通知栏点击后正文卡滞」以及后端能力/功能接入遗漏，历经 r1 → r2 → r3 → r4 四轮实测闭环；版本为 `1.0.6 / 1000006`，完整保留 `1.0.5` 与 r1/r2/r3 冻包，未执行 git commit、推送或 AGC 发布。
   - **通知防误报与防漏发**：`RemoteNotificationCoordinator`、`LiveWsDecoder`、`LiveConversationMappers` 统一将主回合终态、待审批快照及 detached 后台任务纳入结算，禁止普通正文/标题/meta 更新及子代理回合触发主回合完成；`session` 帧缺顶层 `event_created_at` 时回退 `session.updated_at`，乱序摘要不覆盖终态，`turn.ended` 的 `aborted`/`cancelled` 归约为 `interrupted` 并发送「任务已中断」而非「任务已完成」。
   - **权威短终稿保真、消除回跳卡滞与根治 r2 P0 缺陷 #3**：
     - r1 实测发现缺顶层时间戳漏发、短终稿被旧流式片段覆盖、3 秒慢摘要串行阻塞（3518.3ms）及 `layoutData.title` 401；r2 实测拦下 P0 阻断缺陷 #3（后台完成通知回跳同会话后聊天同步通道冻结）与 LiveView `descPic` 401。
     - r3 在 `ChatStreamController` 彻底闭环缺陷 #3 的 4 条路径：`readSessionCore` 仅严格更旧页走 `extendHistoryFromLateSnapshot`，其余晚到最新页走 `mergeLateLatestTurns` 不再整页丢弃；`mergeHistoryPage` 不再将快照缺席回合写入 `removedTurnIds`（仅显式 `turns.removed` / `/undo` 写入）；`saveSessionSnapshot` / `applySessionSnapshot` 对 `turns`/`rows` 切片隔离并在恢复时重建 `rows`，`onTurnFrame` 改用非原地追加；新增幂等 `ensureListener()` 自愈 WS 监听，并为 `refreshInPlace` 增加异常后 300ms 有界重试与 `KimiChatSync` 日志。同步在 `NotificationSessionRoute` / `WorkspaceFocusStore` / `ChatStagePanel` 落盘同会话先原位刷新再异步校验摘要、`pendingJumpRefresh` OR 不可覆盖闩锁与审批通知原位刷新。
     - r4 将 `LiveViewBridge` 切换为 `LAYOUT_TYPE_DEFAULT` 并新增 `products/default/src/main/resources/rawfile/live_capsule_icon.png`（96×96 PNG）配置 `TextCapsule.icon` 与 `backgroundColor`，将 `StartLiveView Error(401)` 从 r1/r2/r3 彻底清零至 0 次。
   - **队列、工作区与旧宿主 `2.4.1` 兼容**：`ChatQueueDriver` 按原会话隔离后台队列，仅正常终态自动发送；工作区补齐目录刷新/删除确认、本轮 Diff 失败与空态区分、任务首屏竞态、侧聊边界恢复与关闭后流式暂存、Mermaid 离线渲染回退；后端补齐 MCP 2.4.1/2.7.2 原字段保留读写、SSH 订阅按原引擎释放、子代理默认模型读写、任务操作回执、真实 `/rating` 评分、按 OpenAPI 声明门控 `:continue`、旧 transcript `agent` 类型与 `t<N>` 回合号归一，以及 `2.4.1` 文件历史 `turn_id` / `start|end` / `content:null` 兼容（同步更新 `DOCS/PROTOCOL.md` §6.6）。
   - **自动化测试与宿主探针**：全仓 Node 测试 **396/396** 通过（`work/v106-verify/integration-tests-r4.log`，含 r3/r4 新增 6 条回归单测）；`git diff --check HEAD` 通过、`build-profile.json5` 保持 `"signingConfigs": []`。本机隔离 `kimi 2.4.1` 宿主只读探针通过（`work/v106-verify/live-host-241-r3.log`，12 项 MCP 保留原字段、`continueAdvertised: false`、`mutatingCalls: 0`）。
   - **双模拟器实测与终审结论**：
     - **Mate 90 Pro（`127.0.0.1:5557`）**：r3 由 GLM-5.3 Flash 同进程（PID 20911，零 force-stop）连续 5 轮后台完成通知回跳全部首轮命中——第 1 轮短终稿 `963.4ms`、第 2 轮普通完成 `971.7ms`、第 3 轮 3 秒慢摘要 `951.8ms`、第 4 轮快照广播 `1316.7ms`（DeepSeek 核实该轮广播在点击后 ~321ms 到达，属刷新后吸收；真实设备 `sync=late-merged snap=1/2` 另在 `14:21:56.448` 重连路径及单测覆盖）、第 5 轮缺顶层时间戳+微乱序 `997.0ms`，后续前台 WS 实时帧即时吸收、中途标题更新零误报、`aborted` 正确弹「任务已中断」且回跳 `1027.9ms`（`work/v106-verify/phone-notification-report-r3.md`）。r4 实测 `StartLiveView Error(401)` 清零为 **0 次**（真实投递胶囊并正常 `StopLiveView`），点击完成通知 93ms 完成 `sync=applied` 一次落地终稿，零崩溃、零 `Material inactive`（`work/v106-verify/phone-r4-liveview-hilog.txt`、`phone-r4-jump-hilog.txt`）。
     - **Pura X Max（`127.0.0.1:5555`）**：完成展开双栏（任务 / 文件树及预览 / Git Diff 与本轮 Diff）、侧边提问草稿暂存及折回窄屏只读回归，`fold-r2/r3/r4-hilog.txt` 零崩溃、零 `Material inactive`、r4 零 LiveView 401。
     - **DeepSeek r4 独立终审（`work/v106-verify/review-deepseek-r4.md`）**：结论 **`clean`**，独立重算 r4 `.app`/`.hap` SHA-256 逐位一致；记录的非阻断后续建议为：旧 `turns` 帧缺少单调性守卫、`ChatStreamController.listening` 只写不读、`refreshInPlace` 仅异常时自动重试、`liveViewEnabled` 仍默认 `true`（与现有契约一致、设置入口继续隐藏）、r4 落地截图顶部为 HDS 转场模糊中间帧（稳定态见 r3 截图）。
   - **未覆盖范围与后续跟进**：物理真机硬件（HDS 真机光感、智感握姿、震动、扫码、平板三栏）、HarmonyOS 6.1 / API 23 兼容降级、公网 `code-rc.kimi.com` / `code-rc.kimi.ai` 真实会话写入、真实 SSH 双宿主并发、AGC 正式实况窗权益审批，以及在 r4 包上重跑冷启动非偏好账号路由与通知直批全矩阵（r2/r3 已覆盖部分场景）。

10. **1.0.6 r5 全量体验与代码体检、折叠屏滚位保持及历史待办清零（2026-12-02，r5 冻结候选包，413/413 通过，GLM 独立审查 `clean`）**
   - **分工与范围**：在 r4 基础上由 4N 执行全量体验与代码审查、DeepSeek 执行底层同步/协议/状态机调研；明确缺陷与除外部受限项（备案、AGC 权益、真机硬件）外的历史可解决待办全部一次性落地——GPT 负责 8 个后端/状态机/测试文件，4N 负责 38 个前端原生 UI/交互文件，GLM-5.3 Flash 负责独立审查（`work/v106-verify/review-glm-r5.md`，结论 `clean`），主会话负责整体编译、验签、模拟器实测与肉眼复核精修。
   - **后端、协议与状态机闭环（GPT）**：
     - 修复 **P1 `RcSocketEngine` 重连回调阻断**：`resubscribeAll` 单条订阅发送失败仅告警并继续重放其余订阅，`finishNegotiation` 在连接仍有效且代次匹配时照常广播 `onSocketReconnected` 与 `onConnectionReady`。
     - 修复 **P2 冷启动通知路由非偏好账号/区域竞态**：`EntryAbility.restoreRemoteSession` 通用分支先置 `notificationSessionLoading`，等待 `await restoration` 完成后再按最新 `notificationRouteSeq` 与 `coldLocal` 打开通知；校验或切换失败保留未消费路由不吞通知。
     - 落地 **折叠屏跨壳层滚动快照底层契约**：`ChatSessionCache` 扩展 6 字段 `ChatScrollSnapshot`（含 `anchorRowKey`、`anchorOffsetRatio`、`savedAtMs`），`ChatStreamController.saveUiScrollState(..., sessionId?)` / `readSavedUiScrollState(sessionId?)` 改以 `sessionId` 隔离跨会话写入、允许同会话旧壳层卸载落盘。
     - 补齐 **旧 `turns` 帧单调性守卫**（旧帧只合并不缩表、不移动游标，不误伤 `/undo` 与 REST 权威缩表）、删除 `ChatStreamController.listening` 死字段、`refreshInPlace` / `bridgeHistory` 软失败（`'ok' | 'stale' | 'retryable'`）300ms 有界单次重试。
     - 补齐 `RemoteNotificationCoordinator.reconcileActiveSessions` 20 页上限保护，以及 10 秒窗口同会话完成通知复用 ID + 超过 3 个不同会话突发完成时聚合为「另有 N 个会话已完成」摘要更新（点开最近完成会话，绝不合并审批/提问）。
   - **原生 UI、折叠屏滚位与全量历史项清零（4N + 主会话实拍精修）**：
     - **P1 折叠屏折展保留滚动位置**（`ChatStagePanel.ets`）：修复同会话重挂载过早写死 `renderedRevision`、补充 `anchorRestoreGuardUntil` 保护期、按 `anchorRowKey + anchorOffsetRatio` 结合三级退避重试（36/120/300ms）恢复位置并收紧 `handleViewportWidthChanged` 仅 `atBottom` 时吸底，同时明确保留切会话滚底、流式跟底、点胶囊回底以及通知回跳强制滚底覆盖旧阅读位置。
     - **P1/P2 新查缺陷与历史走查项**：补齐 4 处深色输入框（`ApprovalDock`、`PlanReviewCard`、`AskUserQuestionCard`、`ComposerSheetPanels`）的 `fontColor`/`placeholderColor`/`lineHeight`；`historySyncNotice` 迁至顶部悬浮可点击重试/关闭胶囊；修复 `PromptQueueStrip` 空队列仅有错误提示时误显「0 条消息排队中」并补关闭键与行距；`QuotaUsageCard.formatQuotaResetHint` 本地化格式化账号额度重置时间；闭环 `L-04`（折叠态侧栏进设置自动关抽屉 + 大屏返回键归零状态）、`C-06`（分支名尾段保留缩写 + 滚动半透明顶栏底罩）、`W-01/W-02`（窄屏未选文件列表撑满、选中折叠单行摘要条、文件页签单行头部 + 搜索按钮）、`S-07`（隐私同意弹窗接分级字号、原生 `chevron_left` 返回键与 `Flex` 换行）、通用组件分级字号（`StatusPlaceholderCard`、`SearchableGroupedList`、`ProtocolUpgradeNoticeBanner`、`SessionRatingCard`、`ComposerCapsule` `/` 联想 `Scroll` 限高）、7 处控件触控热区扩至 ≥ 36vp、`A-03` 图标统一（主会话实拍发现消息底栏 `sys.symbol.more` 渲染为四宫格后，精修 `UserMessageCard` / `AssistantMessageCard` 为原生极简三圆点），以及文案去技术码、`SmartUiSandboxSheet` 暗色描边、`ToolGroupCard` 透传 `compactWidth`、`SettingsCenterPanel` 定时器清理与实测高度锚点、`RenameInputSheet` 底部留白。
   - **测试、实测与验证证据**：
     - **全仓 Node 测试**：**413/413 通过，0 失败**（`work/v106-verify/integration-tests-r5.log`，较 r4 净增 +17 项）。
     - **Pura X Max（API 26 折叠屏）**：连续 **10 次展开 ↔ 折叠往返** 100% 零跳底、零漂移（每次折回锚点精确落回 `y=282`），点「有新消息」正常滚底；`L-04`、`C-06`、`W-01/W-02`（空列表撑满 + 选中折叠摘要条 + 单行路径头）、账号额度重置时间本地化（实测线上账号显示 `今天 18:01 重置` / `12月7日 13:01 重置`，0 原始 ISO）、月之暗面双栏全部实拍核图确认；全量 13,395 行 `hilog` 零崩溃、零 `Material inactive`、零 LiveView 401（`work/v106-verify/r5-fold/`）。
     - **Mate X7（API 26，r5 通知实测）**：先在 Mate 90 Pro 实拍验证首次启动 `S-07` 隐私同意弹窗与《用户协议》原生返回键（随后查明 Mate 90 Pro 模拟器先前被 SIGKILL 强杀导致其系统 `BMS` SQLite `router_map_V2` 数据库损坏，属模拟器系统盘异常，非应用包缺陷），遂在干净 Mate X7 上安装同份 r5 `.hap`（18 条路由完整加载）连接隔离测试宿主 `127.0.0.1:18796` 完成两项端到端实测：① 停在中段历史（`R5_TURN_05/06`，挂「回到底部」胶囊）退后台，点完成通知 **`1128.6ms`** 自动覆盖旧锚点滚底直达短终稿 `R5_NOTIFY_FINAL_OK_LIVE`；② 10 秒窗 4 会话突发完成，前 3 条独立推送、第 4 条触发「另有 1 个会话已完成 · 突发验收会话 4」并点击精准跳转至目标会话；精修重签后复拍确认消息三圆点与新文案无误，全量 18,362 行 `hilog` 零崩溃、零 `Material inactive`、零 LiveView 401（`work/v106-verify/r5-matex7/`）。
   - **非阻断后续建议与仍受限外部项**：GLM 记录的 3 项非阻断建议（`RcSocketEngine.ets:678` observer 回调包 try/catch、`applyPendingScrollRestore` 重入透传原 attempt、连续失败重置 `dismissedSyncNoticeText`）留待后续迭代；仍受限外部项仅剩域名备案后线上服务接入、AGC 正式实况窗权益审批、物理真机硬件专项（真机 HDS 光感、智感握姿、震动、ScanKit、MatePad 三栏、HarmonyOS 6.1/API 23 降级）与真实公网/SSH 长链路写入。本机受损的 Mate 90 Pro 模拟器可在 DevEco Studio Device Manager 中执行 Wipe Data 恢复。
