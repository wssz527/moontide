# AGENTS.md — Kimi Code 鸿蒙原生远程控制端（kimi-code-harmony）全局开发总纲

> 本文件为项目的最高架构与协作准则。任何研发会话在开始编码、回答架构问题或修改文件前，必须先完整读取本文件及根目录下的 `PROGRESS.md`。

---

## 1. 项目定位与三条绝对红线（严禁偏离）

1. **核心定位**：围绕 Kimi Code 官方公网远程控制（国内 `code-rc.kimi.com` / 海外 `code-rc.kimi.ai`）构建的 **HarmonyOS 7 原生多形态移动控制客户端**。对外品牌名称为 **「月引」**，定位为独立开发的第三方 HarmonyOS 客户端，与 Kimi / 月之暗面（Moonshot AI）无隶属关系，所有用户可见文案严禁冒用官方客户端表述。
2. **公网全能 + 移动端触屏点选重构**：100% 承接公网远程控制实际可用的全部核心能力——多电脑切换与设备大厅、工作区会话与套餐额度、流式对话与工具轨迹、运行中消息排队与插队（Steer）、单条撤回（`/undo`）、一键权限审批、触屏分级点选电脑文件引用与手机附件上传、模型/思考深度/权限与 `Plan / Goal / Swarm / Tower` 模式、右侧精简 3 页签工作区（`任务` / `文件` / `改动`，默认 `任务`）、顶栏右上角唤起的只读侧边提问悬浮窗、以及精简分组设置（外观与阅读、对话习惯、账号与额度、智能体与会话、默认折叠且仅含开关的 MCP 服务、设备与 SSH、关于与反馈）。明确移除公网不可用的桌面内置浏览器与交互式 PTY 终端页签（AI 返回链接调用本机浏览器/ArkWeb 打开），不在手机端承载桌面级运维（实验室、插件市场、Hooks、Skills 目录、WebBridge、MCP 增删改、Computer Use、浏览器操控），也不内置独立语音转写功能（直接复用鸿蒙系统键盘语音输入），将桌面键鼠的 `@` 和 `/` 逻辑全面重构为手机单手分级点选与轻量联想体验。
3. **三条绝对红线（明确不做）**：
   - **红线 A**：不在手机本地移植或运行 Kimi Code 执行环境（Shell、Git、编译与文件读写全部在远端宿主机电脑执行）。
   - **红线 B**：不与 Kimi Work 联动，不尝试跨应用沙箱读取官方 Kimi App 登录态。
   - **红线 C**：严禁编写 HTML/CSS 网页原型模拟界面；所有 UI 直接使用 ArkTS 原生组件在正式工程目录中编写，并通过真机/模拟器实测验证。

---

## 2. 总体五阶段开发流程（正式框架一步到位 + Mock UI 真机先行）

项目严格按以下 5 个阶段单向推进，禁止跨阶段混写代码：

- **Phase 1：协议测绘与抽象数据源契约（Session 01）**
  - 基于官方远程网页抓包与 OpenAPI / AsyncAPI 样本编写 `DOCS/PROTOCOL.md`。
  - 在 `commons/core_network` 定义全量业务数据模型与统一数据源接口 `IRemoteDataSource`（解耦 UI 与真实网络）。
- **Phase 2：正式 8 模块工程骨架 + HDS 视觉基座 + 多形态壳层（Session 02）**
  - 一步到位搭建 `commons / features / products` 正式工程配置、路由表、跨模块状态总线 `WorkspaceFocusStore`。
  - 完成 `core_design`（语义色 Token、`MaterialGate` 光感封装、断点与 `ContainerReader`）及三大自适应壳层。
  - 实现内置 `MockRemoteDataSource` 及多场景演示/调试切换能力。
- **Phase 3：全量业务原生 UI 与动效真机定稿（Session 03）**
  - 完全基于 `IRemoteDataSource` 与 `MockRemoteDataSource` 完成四大业务模块（`feat_devices` / `feat_chat` / `feat_workspace` / `feat_settings`）全部原生界面：对齐官方 Kimi 视觉色板、启用 HarmonyOS 7 原生光感与 `HdsSideBar` / `HdsNavigation`、落地「方案 A 无底栏壳层 + 全分级点选极简输入浮卡 + 精简 3 页签工作区 + `:btw` 居中悬浮小窗」、弹簧动效、`geometryTransition` 一镜到底与智感握姿适配，并在模拟器/真机完成双形态深浅色实测验收。
  - **关键保留策略**：真机视觉定稿后，`MockRemoteDataSource` 永久保留为内置「示例演示电脑（Demo MacBook Pro）」，用于新用户免配对体验及华为应用市场人工审核防拒审；调试场景切换入口统一下沉至设置页高级二级入口，不占主界面空间。
- **Phase 4：UI 冻结，接入真实登录、扫码与 Rcp/WebSocket 引擎（Session 04）**
  - 锁定已定稿的视图层组件，实现 `ArkWeb` 登录提取 Cookie 存入 `AssetStoreKit`、`ScanKit` 扫码配对、`RcpClient`（含 504 休眠转换与带 Cookie 二进制下载）与 `RcSocketEngine`（含 16ms 流式帧合并与指数退避探活）。
  - 实现 `LiveRemoteDataSource` 并完成真实电脑 `kimi rc` 联调。
- **Phase 5：深度能力闭环、鸿蒙系统特性收尾与 Android 错峰启动（Session 05 & 06）**
  - 打通手机附件上传与电脑文件真实下载保存（`@kit.CoreFileKit`）、AI 返回链接调起本机浏览器/ArkWeb 打开、鸿蒙 `LiveViewKit` 实况窗、`Continuation` 手机平板接力与分级触感反馈。
  - 鸿蒙核心交互验证闭环后，开启独立 Android 原生工程（Kotlin + Jetpack Compose + Material 3 Adaptive），100% 复用 `DOCS/PROTOCOL.md`、状态机逻辑与色彩间距语义。

---

## 3. 会话中途沟通与防跑偏协作协议（AI 必须遵守）

1. **探讨与修改分离**：当用户在会话中途提出疑问、对比想法或发散讨论 UI/交互细节时，**先给出简明方案建议并等待用户明确拍板**；未经用户确认，严禁擅自大面积修改已验收通过的文件。
2. **阶段边界锁**：严格遵守当前会话所属的 Phase 边界。例如在 Phase 3 调整 UI 时，若发现需要补充数据字段（如套餐额度、消息排队/Steer、单条撤回、本轮 Turn Diff），只允许同步补充 `IRemoteDataSource` 与 `MockRemoteDataSource`，严禁提前编写未调通的真实 `rcp` / `webSocket` / `ArkWeb` / `ScanKit` / `AssetStoreKit` 代码。
3. **状态持久化同步（`PROGRESS.md`）**：每完成一个子任务，或在与用户中途沟通后敲定了新的设计变更（如调整布局比例、新增快捷指令），必须主动更新根目录 `PROGRESS.md`（记录：① 当前所处 Phase、② 已完成文件清单、③ 本轮沟通拍板的变更点、④ 下一步待办），确保随时切换新会话均可无缝续接。

---

## 4. 工程分层、技术栈基线与模块职责

### 4.1 编译与兼容基线
- **SDK 版本**：纯语义化版本 `compileSdkVersion: "26.0.0"`、`targetSdkVersion: "26.0.0"`（HarmonyOS 7.0 API 26）；兼顾存量 HarmonyOS 6.1 真机测试时设置 `compatibleSdkVersion: "6.1.0(23)"`，所有 API 26 新增接口（如 `uiMaterial`、`ContainerReader`）必须包裹 `canIUse` 判断并提供平滑降级。
- **API 26 光感材质声明**：`products/default/src/main/module.json5` 必须配置 `metadata` 项 `ohos.arkui.UIMaterial.state = enable`，确保系统级沉浸光感材质在 HarmonyOS 7 设备上生效。
- **包形态与依赖铁律**：单 Entry HAP + 7 个静态共享包 HAR。严格遵循单向依赖：`products/default` -> `features/*` -> `commons/*`；**严禁 `features` 四个模块之间横向相互 import**，跨面板联动统一通过挂载在 `AppStorageV2` 上的 `WorkspaceFocusStore` 状态总线驱动，二级页面跳转统一走 `module.json5` 系统路由表 `routerMap`。
- **代码硬约束**：纯 ArkUI 状态管理 V2（`@ComponentV2` / `@ObservedV2` / `@Trace` / `Repeat`），严禁混用 V1 装饰器；严格 ArkTS，严禁出现 `any`、`unknown`、`Object`。
- **Release 签名与打包**：仓库内 `build-profile.json5` 保持 `"signingConfigs": []` 不入库；本机通过 DevEco Studio `Project Structure → Signing Configs` 生成官方加密 `signingConfigs` 后，既可直接保留在本地，也可将加密后的 `signingConfigs` 数组移至仓库外的 `~/.ohos/moontide-signing/hvigor-signing-configs.json`（由根目录 `hvigorfile.ts` 在 `nodesEvaluated` 阶段自动注入）。发版构建直接调用 `hvigorw --mode project -p product=default -p buildMode=release assembleApp --no-daemon`，无需读取任何明文口令文件。

### 4.2 八大模块目录划分
- `commons/core_design`：对齐官方 `Kimi Code.app` 的月之亮面/月之暗面语义色 Token（细分强调、链接、选中、进度与中性状态语义色）、分级字号缩放工具（`scaleFontSize` 全额缩放阅读与列表文字、`scaleChromeFontSize` 对顶栏/按钮/徽章封顶 1.10 倍）、跨模块复用的纯展示额度卡组件 `QuotaUsageCard`、`PressableRow` 按压反馈、`HapticFeedback` 分级触感反馈、`MaterialGate` 光感封装（跟随系统能力自动降级，严格限定合法作用域，杜绝 `Material inactive`）、横纵断点观察器（含小窗 `isFloatingWindow` 护栏，不误入 `outer_mini`）+ `ContainerReader`、通用状态卡片。
- `commons/core_network`：`IRemoteDataSource` 接口、`MockRemoteDataSource`（演示电脑、套餐额度、排队/Steer、单条撤回、本轮 Turn Diff、实验室与插件全量假数据）、`LiveRemoteDataSource`（`abortPrompt` 正常收敛 `40903`、`updateConfig` 串行队列与代次/能力位同步、`:btw` 目标绑定关闭句柄、协议前向兼容护栏与 `SmartUiPayload` 契约）、`RcpClient`（空体 `POST` 自动补 `{}` 防 415，隔离 SSH 代理 502/503/504 不污染主宿主机全局 `HOST_SLEEPING`，`uploadMultipart` 附带 UTF-8 `name` 字段）、`RcSocketEngine`（含 16ms `FrameBatcher`）、三层 URL 路由拼接器（中转平台级 / `/devices/{deviceId}/...` 单机透传级 / SSH 代理级）、Server API 模型。
- `commons/core_storage`：`AuthVault`（`@kit.AssetStoreKit` 加密存储凭证）、`relationalStore` 设备与会话摘要缓存、`PersistenceV2` 轻量偏好（含模型收藏、工作区置顶与自定义顺序、最近使用 Skills、「已完成」分组模式与项目折叠记忆、通知开关与隐藏演示入口；实况窗开关在 AGC 权益获批前隐藏界面入口但保留底层 `liveViewEnabled` 存储）、`AppEndpoints` 线上端点预留配置（备案生效前默认全部关闭，不发起线上请求）、`ScanKit` / `LiveViewKit` / `CoreFileKit` / `vibrator` 系统能力封装。
- `features/feat_devices`：左侧 `HdsSideBar` 三段式内容——顶部固定受控电脑切换卡（显示友好主机名及在线/504 休眠状态、点击进入「设备大厅」切换电脑、进入演示电脑或扫码配对）+ 新建会话 + 搜索；中部滚动会话列表（支持运行中项目优先排序、工作区置顶与自定义排序、进行中 / 已完成切换，单条左滑归档或标完成；「已完成」页签默认按项目分组折叠并记住展开状态，可切换「按项目 / 按时间（今天 / 昨天 / 本周 / 更早 吸顶分组）」）；底部固定区紧贴拇指区放置复用于 `commons/core_design` 的 **套餐额度紧凑卡（`QuotaUsageCard`）**（对应 `GET /api/v1/oauth/usage`，展示 `5h` / `7d` 细进度条与百分比，点击直达账户与用量详情）与 **设置入口**（仅显示主题名「月之亮面 / 月之暗面」，不附光感后缀）；以及 Phase 4 的 `ArkWeb` 登录桥接页（提取 Cookie 后即销毁）与扫码配对。
- `features/feat_chat`：基于状态管理 V2 与带会话作用域唯一键的列表渲染的纸面文档式流式消息列表、默认折叠的思维链与连续工具分组 `ToolGroupCard`、普通正文态 `NotifyUserCard`、按模型整轮回复合并的消息底栏（仅整轮最后一条非空正文显示，外露「复制 + 侧边提问 + `···`」，`···` 菜单仅放「引用整条」与「从此处分叉」）、会话级客户端可取消/可编辑/可插队排队（`LocalPromptQueueStore`，远端其他客户端排队项仅提供「插队」）、单条消息撤回 `/undo`、底部吸顶光感审批条（适配智感握姿）；底部 **32vp 大圆角极简浮卡输入框**——上方动态芯片区挂载已选电脑文件、已上传手机附件、已激活任务模式或 Skill（支持点 `×` 移除并清理暂存上传），输入 `/` 在输入框上方弹出轻量 Skills 联想浮层（最多 5–6 条、最近使用置顶、匹配高亮、无匹配可一键转入 `+` 面板搜索、删 `/` 自动收起、兼容外接键盘），底部控制行极简呈现为左侧 `＋` 扩展总入口 + 常驻权限小图标（点按切换档位、不可取消） + 一行极轻无边框灰字显示当前 `模型 · 思考强度`（防误操作且点文字直达切换）+ 右侧发送/停止按钮（不做 App 内语音转写，不堆叠多排小药丸）；点击 `＋` 呼出原生半模态/宽屏 Popover **全分级点选面板**：
  1. 文件区双主按钮：**「选择电脑文件」**（原生文件浏览器，顶部提供免打字三切页：`最近改动` / `浏览目录` / `搜索文件`，多选确认生成文件芯片）与 **「上传手机文件 / 图片」**（调用鸿蒙原生 `PhotoViewPicker` 与 `DocumentViewPicker` + `fileIo` 真实读取，按 `image` / `video` / `file` 协议提交）；
  2. 模型与运行参数分级点选：默认收起的模型选择器（支持搜索、按供应商分组、收藏置顶与跨代切换确认弹窗，不展示冗余「强制思考」徽标）、思考强度（关 / 低 / 高 / 最大，按模型能力置灰不支持档位）、三档权限（始终询问 / 必要时询问 / 完全自动）；
  3. 任务模式开关：`Plan` / `Goal` / `Swarm` / `Tower`；
  4. 快捷功能与 Skills：支持搜索过滤 50+ Skills 与最近使用置顶，直接点选激活当前会话可用 Skills，并列提供压缩上下文、分叉会话、重载配置、导出记录等常用操作按钮。
- `features/feat_workspace`：按公网真实能力精简为 **3 个核心页签**（`Tabs + TabContent` 按需挂载并虚拟化列表）——① **`任务`**（默认首页签，基于 WS `task.watch` / `task.output` 的实时任务输出日志流、子 Agent 树与一键停止）；② **`文件`**（电脑目录树浏览、搜索、代码/MD/JSON/PDF/CSV/图片预览、一键引用回对话或下载）；③ **`改动`**（Git Diff 树状/Hunk 审阅与本轮 Turn Diff，本轮无差异时自动定位首变动文件）。移除公网不可用的「内置浏览器」与「交互式 PTY 终端」页签（AI 返回链接调用本机浏览器/ArkWeb 打开）。只读 **「侧边提问」**（协议对应 `:btw`）移出右侧工作区页签，收纳进顶栏菜单/入口并支持暂存与生成中状态圆点指示，点击后以 **居中悬浮小窗** 呈现（四周留出半透明遮罩透出主会话，只展示 `fork_boundary` 之后的内容，思考默认折叠、工具调用如实展示，关闭或点外缘仅收起并暂存内容与后台流式更新，浮窗内提供与关闭键分离的「新建提问」入口；新建提问、切会话、切电脑、登出或退应用时触发远端 `:close`）。
- `features/feat_settings`：按「这台手机」与「受控电脑本机」分组并在首页平铺常用开关，大页内容推入子页——① **这台手机**：账号与额度（个人信息 + 复用 `core_design` 的 `QuotaUsageCard` 展示额度与重置时间 + 账号列表与添加/退出）、外观与阅读（首页平铺主题「跟随系统 / 月之亮面 / 月之暗面」、分级字号四档及三行实时预览、边缘微流光与系统通知开关）、对话习惯（首页平铺运行中发送默认行为、思考与工具折叠、分级触感反馈、智感握姿）、关于与反馈（独立第三方品牌声明、更新检查、按 `AppEndpoints` 门控的问题反馈与脱敏诊断报告导出、完整用户协议/隐私政策与隐藏开发者选项）；② **受控电脑本机**：智能体与会话（默认模型/供应商/思考深度/权限、Plan、子代理默认模型、自动标题）、MCP 服务（首页默认折叠、展开后每项仅提供开关并附电脑端管理尾注）、设备与 SSH（受控电脑信息、SSH 主机与一键同步供应商、已归档与批量归档）。不纳入实验室、插件市场、Hooks、Skills 目录、WebBridge、Computer Use、浏览器操控、MCP 增删改表单、遥测反馈开关、全局 `AGENTS.md` 编辑及桌面端专属配置。直板机与折叠外屏推入原生全屏二级设置页（左右位移转场、右滑返回）；大折叠展开态与平板通过居中模态设置窗承载，窗内使用标准 `Navigation` + 实底 `NavDestination` 推入多级子页，不使用居中弹窗叠弹窗。
- `products/default`：`EntryAbility`（singleton 冷热启动路由、通知回跳、小窗颜色模式与装饰栏同步）、`RemoteNotificationCoordinator` + `LiveViewBridge`（系统通知直批与残缺载荷拦截、API 26 实况窗与全局运行态单源维护）、`ProtocolUpgradeNoticeBanner`、`SmartUiSandboxSheet`（单实例离线隔离 `ArkWeb` 沙箱预览）、全局单层沉浸 `HdsNavigation` 容器、原生 `HdsSideBar` 侧滑缩放抽屉、`AdaptiveRootShell`（按运行态门控边缘微流光）及多形态自适应壳层（`OuterMiniShell` / `PhoneSingleShell` / `SplitBenchShell`）。注意 ArkUI 中 `.bindContentCover` 与 `.bindSheet` 严禁链式挂载在同一节点上，必须分挂于不同容器节点以避免模态槽位相互销毁。

---

## 5. HarmonyOS 7 视觉、光感材质、动效与独有特性铁律

1. **对齐 `Kimi Code.app` 官方极简纸面色板**：
   - **月之亮面（浅色默认）**：纯白画布 `#FFFFFF`、轻雾侧栏 `#F9FBFC`、浅灰用户气泡 `#F5F5F5`、主文字 `rgba(0, 0, 0, 0.90)` / 强文字 `#000000`、次要文字 `rgba(0, 0, 0, 0.60)`、中性细分割线 `rgba(0, 0, 0, 0.08–0.20)`；AI 回复如文档般直接呈现在白纸画布上，**严禁回退旧冷蓝灰底 `#F2F3F7`、满屏 1px 细框卡片与大黑块用户气泡**。
   - **月之暗面（深色）**：纯中性碳黑画布 `#121212`、中性深灰侧栏与浮层、用户气泡 `#292929`（零蓝偏色）。
   - **语义点缀色（平时克制隐身）**：主强调 / Plan 模式 / 电脑文件芯片使用 Kimi 蓝 `#1783FF`（浅色软底 `#E8F3FF`）；待审批与 `/auto` 警示使用琥珀色 `#A9610A`（浅软底 `#FBF1E0`）；在线与 Diff 新增用 `#0E7A38` / `#16C456`；高危拦截与删除用 `#C0392B` / `#FF4756`。
2. **光感材质双轨分流与合法作用域原则（`MaterialGate`）**：
   - 必须在 `products/default/src/main/module.json5` 配置 `ohos.arkui.UIMaterial.state = enable`。
   - 光感统一跟随系统能力自动生效与降级（API 26 启用沉浸材质、API 23 自动平滑降级），**不提供用户手动切换光感档位的界面选项**。
   - HDS 导航层：单层沉浸顶部 `HdsNavigation`（开启滚动动态渐变模糊，严格避让系统状态栏）与原生 `HdsSideBar` 使用 `@kit.UIDesignKit` 的 `hdsMaterial`（`ADAPTIVE` 模式；模拟器可能不完整展示 HDS 视效，以真机为准，但日志必须合法无错）。
   - 系统浮层与合法容器：仅在 API 26 允许的作用域挂载 `@kit.ArkUI` 的 `uiMaterial.ImmersiveMaterial`（关闭材质时必须传 `uiMaterial.Material.empty`，严禁传 `undefined`）；**严禁在普通内容区卡片或长列表消息项上挂载实时材质导致 `Material inactive: out of scope` 告警**；在 API 26 设备上严禁用写死的实底色块或阴影覆盖系统 Dialog / Sheet / 菜单自带的沉浸材质。
   - `HdsVisualComponent` 边缘微流光须保持极度克制（仅作极微弱状态点缀或默认关闭并在设置中可开关），不得喧宾夺主。
3. **物理弹簧曲线与一镜到底转场**：
   - 严禁硬编码生硬线性动画；常规微交互用 `curves.springMotion()`，手势跟手拖拽用 `curves.responsiveSpringMotion()`，带初速度衔接或握姿换边用 `curves.interpolatingSpring()`。
   - 消息流中的代码 Diff 卡片、电脑文件卡片展开预览绑定 `geometryTransition` 共享元素转场实现一镜到底。
   - 严守鸿蒙转场语义：进入二级子页采用**左右位移**，新建会话/扫码采用**上下位移**，`:btw` 居中悬浮小窗采用**柔和缩放与淡入淡出**，编辑/多选状态切换采用**淡入淡出**。
4. **鸿蒙原生独有特性赋能**：
   - **智感握姿**（UI 文案须用全称“智感握姿”）：通过 `@ohos.multimodalAwareness.motion` 监听 `holdingHandChanged`（在 `aboutToDisappear` 必须注销监听），单手握持时平滑将底部审批主操作按钮与回到底部悬浮胶囊调整至握持手拇指舒适侧。
   - **实况窗（`LiveViewKit`）**：后台运行长任务或触发待审批命令时投递胶囊/锁屏卡片；在 AGC 实况窗权益获批前不显示设置开关入口，保留底层实现与存储键待获批后直接放开。
   - **跨端接力（`Continuation`）与分级震动（`vibrator`）**：支持手机当前 `{deviceId}` + `{sessionId}` + 打开文件路径一键接力到鸿蒙平板三栏工作台；回复完成、弹出审批、高危拦截配置不同等级物理触感。

---

## 6. 全形态屏幕断点与壳层路由表（方案 A：无底栏对话优先）

| 设备形态 | 参考视口宽×高 (vp) | 横×纵断点 | 目标壳层与硬性布局规则 |
| :--- | :--- | :--- | :--- |
| **Pura X 折叠外屏** | 326 × 326 (1:1) | sm × md | `OuterMiniShell`：极简任务进度盯盘 + 单屏大按钮批准/拒绝权限 |
| **直板机 / Pura X 展开 / Pura X View / Pura X Max 外屏** | 390×844 / 440×707 / 440×744 / 459×672 | sm × lg | `PhoneSingleShell`（**取消底部常驻 Tab 栏**）：左右功能区默认收起，对话流与 32vp 极简输入浮卡为主舞台；顶部单层沉浸 `HdsNavigation`（严格避让状态栏，左呼出侧栏、中当前会话标题、右轻巧改动胶囊拉起 `bindSheet` 3 页签工作区 + 右上角更多菜单含 `:btw` 四周留边悬浮小窗）；边缘右滑呼出原生 `HdsSideBar`（设备/会话/底部额度与设置入口）；`bindSheet` 限高 ≤ 90%，设置页全屏左右推入；Pura X View 做大圆角安全区避让，Pura X Max 外屏压缩顶底纵向留白 |
| **Pura X Max 展开内屏** | 939 × 664 (10:14) | lg × sm | `SplitBenchShell`（双栏，宽度 ≥ 840vp）：左纯净对话流与极简输入浮卡 + 右常驻精简 3 页签工作区；左侧 `HdsSideBar` 按需滑出；设置通过居中光感模态窗承载，`:btw` 通过四周留边悬浮小窗承载；因纵向仅 664vp，严禁用过高底部半模态遮挡视野 |
| **鸿蒙平板 MatePad** | ≥ 1200 × 800 | xl / lg × md | `SplitBenchShell`（三栏）：左常驻受控电脑/会话/底部额度栏 + 中对话流与极简输入浮卡 + 右常驻 3 页签工作区；设置页通过居中光感模态窗承载，`:btw` 通过四周留边悬浮小窗承载 |

---

## 7. 真机 / 模拟器实测验收底线

- 任何 UI 与壳层重构在交付用户检查前，不能仅凭编译通过结项：必须打包 HAP 安装至本机运行中的 HarmonyOS 7.0（API 26）模拟器或真机并实际拉起运行。
- 必须逐项截屏复核：折叠窄屏浅色与深色首屏、展开双栏布局、左侧 `HdsSideBar`（含底部额度卡）、`＋` 分级点选面板及「选择电脑文件」浏览器、顶栏右上角唤起的「侧边提问」四周留边悬浮小窗、右侧 3 页签工作区。
- 必须核查 `hilog` 日志，确保零 JS 崩溃、零 `Material inactive: out of scope` 告警、顶栏状态栏避让与文字排版无重叠裁切后，再向用户交付验收。
