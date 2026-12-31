# Keymote v1 架构与数据结构规范

> 状态：**活跃设计基线（2026-12-31 同步，`v0.16.0`）**，作为 Keymote 模块边界、数据模型、工具解耦、国际化架构、图标体系及远期多端演进约束的设计规范；语音麦克风源与 BLE ATVV 管线详见 [voice-mic-spec.md](voice-mic-spec.md)，外部声明式 JSONC 配置、热重载与 GUI 增量写回详见 [config-spec.md](config-spec.md)。  
> **1.0.0 前打磨策略**：当前处于 `0.x.y` 正式版前打磨期，优先保证架构、Schema 与交互口径简洁纯粹，不背负历史配置兼容包袱；当前聚焦 macOS 单端正式版，跨平台（Phase 3）暂不推进。  
> 硬件真值边界遵循 [hardware-dossier.md](hardware-dossier.md) 与 [2026-12-21-hid-matrix-report.md](experiments/2026-12-21-hid-matrix-report.md)（严格 `1KRO`、`VID=0x2717 / PID=0x32B8`、`hidutil` 屏蔽与退出恢复、`AB5E0001` ATVV 16 kHz ADPCM HTT-only）。

---

## 1. 模块边界与全景架构图（SwiftPM 强制编译期解耦）

| Target | 依赖 | 职责 |
| --- | --- | --- |
| `KeymoteCore` | 仅 `Foundation`（**禁止 `AppKit`/`IOKit`/`CoreGraphics`**） | 零依赖国际化引擎 `Localization/L10n.swift` 与集中词典 `Resources/Localization/{en,zh-Hans}.json`（支持 `system / zh-Hans / en`、严格英文兜底与 `@TaskLocal` 测试隔离）、集中分类图标库 `KeymoteIconCatalog`（导航 Chrome / 内置层与工具默认图标 / 6 分类 × 12 枚 SF Symbol 精选库）、纯值类型配置模型（`Codable & Sendable`，`KeyID`/`LayerID`/`ToolID` 支持 `CodingKeyRepresentable`，`Layer.icon` 与四大工具 `name`/`icon` 覆盖；内置预设存储语言无关规范名称并在展示层动态本地化）、顶层 `KeymoteProfile` 与外部配置子系统（`JSONCPreprocessor` / `KeyChordDSL` / `ProfileCodec` / `ProfilePatchEncoder` / `ProfileEditingHelpers` / `ProfileValidator` / `ProfileJSONSchema`）、RC003 原始报文解析与边沿差分、ATVV v1.0 协议编解码与 IMA-ADPCM 纯解码器、语音麦源与路由策略模型、虚拟时钟驱动的纯状态机 `KeymoteEngine`（含 `openSettings(OverviewTarget)` 总览深链与 `refreshLocalization` 实时重投影）、四大内置工具引擎（`GridPointerEngine` / `VirtualKeyboardEngine` / `ToolPaletteEngine` / `AppSwitcherEngine`）、内置默认预设 `DefaultKeymap` |
| `KeymoteMac` | `KeymoteCore` + `IOKit` + `CoreGraphics` + `AppKit` + `Carbon` + `CoreAudio` + `AVFoundation` + `CoreBluetooth` + `CryptoKit` | 权限检查（输入监控/辅助功能/蓝牙）、`NativeKeyShield`（`hidutil`）、`RC003HIDSource`（`device+manager` 双路回调去重与强类型 `KeySourceStatus`）、前台应用监听（过滤自身菜单栏与设置窗激活）、`ConfigStore` + `ConfigFileWatcher`（父目录原子保存监听/去抖/SHA256 去重/Last-Known-Good 回滚/Schema 同步/原子最小 Diff `save` 写回与备份）、`CGEvent` 键鼠与 `⌘Tab` 交互会话合成、`KeyChordRecorderCodec`（双向 `CGKeyCode` 与左右修饰位录制解码 + 纯修饰峰值聚合）、120 Hz 平滑指针与带 `CGScrollPhase` 的平滑滚轮驱动、`NSWorkspace` LaunchServices 原生调用、Carbon 输入法状态读取与切换 `InputSourceManager`、`AudioInputDeviceManager`、`RC003BLEAudioSource`、`VirtualMicOutput`、`VoiceSessionCoordinator`（静动分离时序热更新与强类型 `lastNoticeIsWarning`）、`ActionExecutor`（外部命令安全门控 + 非阻塞并发子进程 + 独立串行 `macroQueue`）、`ToolRouter` 协议、运行时总控 `KeymoteRuntime`（含物理键拾取拦截、总览直达设置回调与 `refreshLocalization()` 实时刷新） |
| `KeymoteApp` | `KeymoteCore` + `KeymoteMac` + `SwiftUI` + `AppKit` | 菜单栏控制中心（连接/单色 `bolt.fill` 电量/权限/带图标的当前层及 3+ 层按需下拉切换/语音麦源与路由模式/外部配置状态、报错、外部命令授权开关与一键复制前台 App ID/复位/退出自动恢复屏蔽与输入源）、**原生 CrAnE 极简 GUI 设置窗口**（三组可展开树状侧栏共 7 入口：可展开「按键与层」与「工具」直达四大工具可视化编辑器 + 应用规则 / 手感与时序 / 语音 / 通用与外观 / 配置与安全；支持层与四大工具自定义名称与 6 分类图标、总览 `菜单` 键深链定位、`系统默认 / 简体中文 / English` 实时语言热切换、280ms 防抖自动保存与 50 步撤销重做、开窗进 Dock 与 `⌘Tab`、`⌘W` 仅关窗回落 `.accessory`、`⌘Q` 退出、自定义令牌悬浮滚动条 `KMScrollView` 及统一的 13 颗 `rc003-*.svg` + 线稿品牌图标 `keymote-mark-outline.svg`）、5 方位轻角标 + Clickey 风格全屏 **总览 (`OverviewOverlayView`，主循环层｜按需层｜工具三段分组)**、多工具热配置路由 `ToolCoordinator` 与四大工具控制器（`GridPointerController` / `VirtualKeyboardController` / `ToolPaletteController` / `AppSwitcherController`） |
| `KeymoteCoreTests` / `KeymoteMacTests` | `KeymoteCore` + `KeymoteMac` + `Testing`（Swift Testing） | 102 项确定性单测（16 个 Suite：Core 79 项 + Mac 23 项）：虚拟时钟状态机（含 3 层循环、零模式一次性应用进入自动切层与内置浏览器/影音默认 `appRules`）、统一 `Action` 四分类与总览全量接管（含 `菜单` 键直达设置）、30 秒统一超时自动退出、网格指针 `3+2+1` 6 级裁剪与平滑滑行、虚拟键盘 5 页 10×5 正交布局与通用 `Action`/专有控制解耦、D-Pad 快捷工具盘 4 组卡片/保持打开连发/配置合并、原生 `⌘Tab` 交互应用切换状态机与防卡 `⌘` 安全取消、集中分类图标库与层/工具自定义名称图标往返、外部声明式 JSONC 预处理/扁平 DSL 编解码/最小增量 Diff 写回 `ProfilePatchEncoder`/全局 `motion` 迁移与层引用级联/预设模板合并/深校验/Schema 导出/父目录热重载与 `ConfigStore.save` 备份防回环、全量 i18n 词典键与占位符对齐/系统语言严格英文兜底/内置预设语言无关零 Diff 写回与实时引擎刷新、双向 `CGKeyCode` 与纯修饰键峰值录制解码、命令安全门控、ATVV 16 kHz / IMA-ADPCM 解码与电量解析、多麦源会话级切换/HTT/60s 守护、`NativeKeyShield` 断连自愈、`Codable` 往返、HID 报文解析与边沿追踪（纯 CLT 兼容，不依赖完整 Xcode `XCTest`） |

```mermaid
flowchart LR
  subgraph HW["硬件与输入采集 (Hardware + KeymoteMac)"]
    RC003["RC003 蓝牙遥控器
13 键 · 严格 1KRO · Report 0x01"]
    Capture["NativeKeyShield (hidutil)
RC003HIDSource 双路去重
FrontmostAppMonitor"]
    RC003 --> Capture
  end

  subgraph Core["KeymoteCore (纯 Foundation · 零平台依赖)"]
    Parser["RC003ReportParser
HIDEdgeTracker"]
    Engine["KeymoteEngine 状态机
4 级路由 · 一次性应用切层 · 按需消歧 · 30s 超时"]
    ToolCore["内置工具引擎
GridPointerEngine (6 级四叉树)
VirtualKeyboardEngine (5 页 10×5)
ToolPaletteEngine (4 组卡片盘)
AppSwitcherEngine (原生 ⌘Tab)"]
    Parser --> Engine
  end

  subgraph Mac["KeymoteMac (运行总控与执行管线)"]
    Runtime["KeymoteRuntime
engineQueue · 单调定时器 · ToolRouter"]
    Executor["ActionExecutor
Input / OS / Macro 统一分发"]
    Drivers["macOS 驱动层
CGEvent · 120Hz 运动驱动
NSWorkspace · Carbon TIS · macroQueue"]
    Runtime --> Executor --> Drivers
  end

  subgraph App["KeymoteApp (SwiftUI + AppKit 无焦点外壳)"]
    Menu["StatusBarController
菜单栏 · 权限 · JSON 导出"]
    OverviewUI["HUDWindowController
OverviewOverlayView · 轻角标"]
    ToolsUI["ToolCoordinator
GridPointer · VirtualKeyboard
ToolPalette · AppSwitcher"]
  end

  Capture --> Parser
  Engine --> Runtime
  Runtime --> Menu
  Runtime --> OverviewUI
  Runtime --> ToolsUI
  ToolsUI -. "边沿事件 / Snapshot" .-> ToolCore
  ToolCore -. "统一 performAction" .-> Runtime
```

**核心迭代原则**：`DefaultKeymap.swift` 与 `rc003Default()` 仅作为 `builtin:default` 内置预设数据基线，引擎和驱动绝不硬编码具体按键规则。外部 JSONC 配置热重载已按此边界零重写接入 `KeymoteCore`，后续扩展工具盘、新硬件或多端移植同样保持内核零重写。

---

## 2. 统一术语与核心模型

为避免“层”字滥用，项目收敛为 **4 个顶层一等概念**，并严格区分工具内部的「页」与「级」：

- **物理按键 (`KeyID`)**：开放字符串包装类型（`RawRepresentable, Codable, Hashable, Sendable`），提供 RC003 13 键静态常量（`.power`, `.voice`, `.up`, `.down`, `.left`, `.right`, `.ok`, `.back`, `.home`, `.menu`, `.volUp`, `.volDown`, `.tv`），与底层 HID Usage 彻底解耦。
- **层 (`Layer`)**：**仅指遥控器 13 键主映射**。各层完全独立，不做跨层继承或按键穿透；每层持有一张 `bindings: [KeyID: KeyBehavior]`，未出现的键与未填写的手势默认均为空（无动作）。
- **动作 (`Action` / `KeyBehavior`)**：全局唯一、可复用于物理层按键、虚拟键盘与快捷工具盘的离散动作词典，按底层机制严格拆分为 4 个一等子类型（`ActionCategory`）：
  1. **`EngineAction`（引擎调度 `.engine`）**：切层、锁层、临时前缀、总览、打开工具、复位（引擎内部闭环，不触及 OS API）；
  2. **`InputAction`（纯输入合成 `.input`）**：键码/快捷键组合（`KeyChord`）、鼠标点击、离散滚轮、硬件媒体键（纯 HID/`CGEvent` 合成）；
  3. **`OSAction`（原生系统调用 `.os`）**：直接调用 macOS 系统服务/API——调度中心、显示桌面、应用窗口、启动台、截屏工具、Carbon 输入法切换（`switchInputSource`）、语音开关与多麦源切换（`voiceToggle` / `cycleVoiceMicSource` / `setVoiceMicSource`）、激活应用、运行外部 CLI 命令（不伪装键盘快捷键）；
  4. **`MacroAction`（序列宏 `.macro`）**：由 `MacroStep`（`.input` / `.os` / `.delay(ms:)`）组成的非递归有序多步编排（如成对自动置中符号、`截窗`、应用+快捷键组合），在独立串行 `macroQueue` 执行不阻塞主线程。
  - 单颗物理键的 `KeyBehavior` 绑定 3 种手势：`tap: Action?`、`doubleTap: Action?`、`hold: HoldAction?`（`.trigger(Action)` / `.repeat(Action, ...)` / `.continuous(ContinuousAction)`）。
- **工具 (`ToolID` / `EngineAction.openTool`)**：区别于静态层与普通动作的内置交互微应用（已全部落地四大内置工具：`ToolID.gridPointer` 网格指针、`ToolID.virtualKeyboard` 虚拟键盘、`ToolID.toolPalette` D-Pad 快捷工具盘与 `ToolID.appSwitcher` 原生 `⌘Tab` 应用切换；均支持自定义显示名称与图标）。打开后全量接管全部 13 颗物理按键并展示专属界面，完成、取消、空闲 30 秒或蓝牙断连/休眠后自动关闭并归还控制权。
  - **工具内专有控制与全局 `Action` 严格解耦**：例如虚拟键盘格子分为通用 `.action(Action, absorbsModifiers:)`（与物理层共享同一套 `Action` 与 `ActionExecutor`）与工具私有 `.control(VirtualKeyboardControl)`（留白、修饰键三态、清饰、移位、切屏、退出，不进入全局动作词典）；
  - 网格指针内的四叉树递归深度统一称为 **级 (`Level` / `GridLevelSpec`)**（共 6 级，不再称“层”）；
  - 虚拟键盘内的字符分组统一称为 **页 (`Page` / `VirtualKeyboardPageSpec`)**（共 5 页，不再称“层”）。
- **总览 (`Overview` / `Action.toggleOverview`)**：长按 `Power` 主动打开的全屏接管视图（`OverviewOverlayView`），统一展示全部 **层**（默认内置 `窗口 / 标签 / 影音` 三层）与 **工具**（`网格指针 / 虚拟键盘 / 工具盘 / 应用切换`）的 13 键三手势说明；打开后全量接管物理按键，支持 `←/→`（或 `音±`）切换、`↑/↓` 在层组与工具组间快跳、`OK` 直接切入该层或启动该工具、`菜单` 直达设置窗口对应层/工具编辑页、`返回/电源` 纯关闭不漏键。
- **键位组合 (`KeyChord`)**：由 `modifiers: [ModifierKey]`（严格区分左右修饰键 `leftControl/rightControl/...` 及 `fn`）与可选 `key: KeyboardKey?` 组成；当 `key == nil` 时表示**纯修饰键组合**（支持 `fn` 以及左右区分的纯修饰键热键）。

```mermaid
flowchart LR
  subgraph Entry["绑定入口 (同一动作 · 不同路径)"]
    LayerKey["物理层 13 键 (KeyBehavior)
短路径高频入口"]
    OSKCell["虚拟键盘格子 (VirtualKeyboardKeyKind)
全量兜底入口"]
  end

  subgraph GlobalAction["全局统一 Action 四分类 (可开放给用户配置)"]
    EngAct["EngineAction (.engine)
切层 · 总览 · 启工具 · 复位"]
    InAct["InputAction (.input)
键码/快捷键 · 鼠标 · 滚轮 · 媒体键"]
    OSAct["OSAction (.os)
调度/桌面/窗览 · 截栏 · 切中英 · App · CLI"]
    MacAct["MacroAction (.macro)
有序 MacroStep (.input / .os / .delay)"]
  end

  subgraph PrivateCtrl["工具私有控制 (不进全局 Action)"]
    VKCtrl["VirtualKeyboardControl
留白 · 修饰三态 · 清饰 · 移位 · 切屏 · 退出"]
    GridCtrl["GridPointer 空间裁剪控制"]
  end

  subgraph Exec["统一执行管线 (零重复逻辑)"]
    CoreExec["KeymoteEngine
内部状态流转"]
    HostExec["ActionExecutor
CGEvent · NSWorkspace · Carbon TIS · macroQueue"]
  end

  LayerKey --> GlobalAction
  OSKCell --> GlobalAction
  OSKCell -. "工具私有分支" .-> VKCtrl
  EngAct --> CoreExec
  InAct --> HostExec
  OSAct --> HostExec
  MacAct --> HostExec
```

---

## 3. 输入路由与层选择优先级（单层生效）

任意时刻按以下优先级路由物理按键（层间无键级合并/穿透）：

```mermaid
flowchart TD
  Edge["物理按键边沿 (KeyID Down/Up)"] --> T1["1. 交互工具 Tool (网格指针 / 虚拟键盘)
全量接管 · 电源/语音暂作配置级回退"]
  T1 -- "未打开" --> T2["2. 全屏总览 Overview
电源长按全量接管 · 浏览/切层/启工具"]
  T2 -- "未打开" --> T3["3. 临时前缀层栈 Transient (&osl / Leader)
犹豫弹提示 · 触发或超时自动清栈"]
  T3 -- "空栈" --> T4["4. 当前选中层 (Current Layer)
初始为底座层窗口；电源/总览/菜单栏可随时切层
切入命中 appRules 的应用触发一次切层；未命中维持原选中层"]

  Guard["统一安全闭环
30s overlayIdle 自动收起 (按键续期 · 语音按住顺延)
断连 / 休眠 / 退出自动清修饰与关工具"]
  T1 -.-> Guard
  T2 -.-> Guard
```

1. **工具 (`Tool`)**（网格指针、虚拟键盘、应用切换等；开启时全量接管原始按键边沿事件）
2. **总览 (`Overview`)**（长按电源主动开启时全量接管 13 键，供浏览并切入各层与工具）
3. **临时前缀层栈 (`Transient`，角标显示 `前缀`)**（统一 `&osl` 一次性层与 Leader 多步命令树；犹豫超过 `prefixHintDelayMs` 自动弹出非接管前缀提示，触发叶子动作或按未绑定键/超时后自动清栈）
4. **单一当前选中层 (`Current Layer`，初始为 `Base` 底座层)**：彻底取消“手动锁定 / 自动”双模式心智负担：
   - 随时可通过 `Power` / 总览 / 菜单栏切换至任意层；
   - **应用进入一次性自动切层 (`App-Aware`)**：切换至命中 `appRules` 的前台应用时自动切换一次目标层，下次再次进入该应用重新触发；切入未命中任何规则的应用时**维持原选中层不变**（遥控器未连接时静默跟层不弹 HUD 胶囊打扰）；
   - 启动、复位（`resetAll`）或 `resetLayer` 时回到 `Base` 底座层（`窗口`）。

---

## 4. 按需延迟消歧与防卡键

在 `keyDown` 时锁定当前层解析到的 `KeyBehavior`，按已填手势自动选择最低延迟路径：

1. 仅配 `tap` → `keyDown` 0ms 立即触发。
2. 仅配 `hold = .continuous` 或 `.repeat(fireOnDown: true)` → `keyDown` 0ms 立即开始持续态/首拍。
3. 配 `tap` + `hold`（无 `doubleTap`）→ 提前 `keyUp` 立刻触发 `tap`，达 `holdMs` 立刻切入 `hold`。
4. 配 `doubleTap` → 首次短按 `keyUp` 后开启 `doubleTapWindowMs` 窗口；窗口内再按同键在第二次 `keyDown` 立即触发 `doubleTap`；窗口内按其他键时立即冲刷提交挂起的 `tap` 再响应新键。
5. **防卡键与无操作自动收起闭环**：蓝牙断连、系统休眠、应用退出或 `.resetAll` 时，引擎自动发射 `.endContinuous` 与 `.closeTool`，驱动层同步释放所有按住的修饰键与运动定时器；总览、网格指针与虚拟键盘统一内置 **30 秒无操作自动退出**（`TimingConfig.overlayIdleTimeoutMs = 30_000`，任意按键自动续期，按住语音等持续态时顺延不误退）。

---

## 5. 默认 3 层预设绑定（`窗口 → 标签 → 影音`）

面向开箱即用与大众 macOS 通用习惯，默认预设（`builtin:default`）收敛为 **3 个独立层（`窗口` / `标签` / `影音`）**，不掺杂个人私有热键或外部 WM 命令（用户个人偏好通过 `~/.config/keymote/config.jsonc` 增量覆盖）：

- 三层通过 `Keymap.layerOrder = [.window, .tab, .media]` 排序（`baseLayerID = .window`），保持跨层一致的全局锚点键：
  - **电源 (`Power`)**：单击松手即顺向切换下一层（无双击等待窗口，实现 0ms 松手切层）/ 长按（≥ 260ms）`Action.toggleOverview` 打开全屏 **总览 (`Overview`)**（工具内按电源自动退出工具并切层或直达对应工具总览页签）
  - **语音 (`Voice`)**：短按触发 **双击 `fn`**（`voiceToggle(fn, tapCount: 2)`，匹配 macOS 原生听写与微信输入法/主流语音工具免提开关，避开单按 `fn` 弹表情/切语言冲突，200ms 双击消歧窗）/ 双击循环切换麦源（`cycleVoiceMicSource`）/ 长按 **按住 `fn`**（`voicePushToTalk(fn)`，匹配微信输入法/Wispr Flow/Typeless 等默认按住说话，0 额外延迟）；工具内使用语音不退出当前工具
  - **OK 长按 / TV 三手势工具锚点**：全层一致进入 **网格指针**（`OK` 长按）、**虚拟键盘**（`TV` 单击）、**D-Pad 快捷工具盘**（`TV` 双击 200ms 消歧窗）与 **原生 `⌘Tab` 应用切换**（`TV` 长按 220ms），避免切层后工具入口漂移；`Menu` 按层专精（`窗口` 层切应用/聚焦搜索、`标签` 层刷新/新建标签/地址栏、`影音` 层全局后台媒体控制）
  - **内置一次性应用自动切层（`DefaultKeymap.defaultAppRules`）**：切入主流浏览器（Safari / Chrome / Arc / Dia / Edge / Firefox / Brave / Vivaldi / Opera / Orion / Zen / Comet）自动切入 `标签` 层；切入主流影音应用（Apple Music / Apple TV / Podcasts / QuickTime Player / Spotify / IINA / VLC / Infuse / mpv / 网易云音乐 / QQ 音乐 / 哔哩哔哩）自动切入 `影音` 层；切入未命中规则的应用时**维持原选中层**。同应用内可随时按 `Power` 自由切层，下次切走再进入该应用会重新触发（可在个人配置用 `appRulesMode: "prepend"` 增量追加，或 `"appRules": []` 关闭）。

### 5.1 `窗口` 层（`.window`：底座层 · 通用桌面光标与原生窗口/空间调度）

| 物理键 | 手势 | 动作 |
| --- | --- | --- |
| `Power` | `tap` / `hold (.trigger)` | 单击切换至 `标签` 层（无双击等待）/ 长按打开全屏 **总览 (`Overview`)** |
| `↑ / ↓ / ← / →` | `tap` / `hold (.continuous)` | 单击：方向键（`↑ / ↓ / ← / →`）；按住（≥ 180ms）：120 Hz 平滑变速移动鼠标光标（加速至 `1200 pt/s`） |
| `OK` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：鼠标左键；双击：回车（`Return`）；长按（≥ 240ms）：打开内置 **网格指针工具 (`ToolID.gridPointer`)** |
| `Back` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：`Cmd+\``（同应用多窗口循环）；双击：应用启动台（`os:launchpad`）；长按（≥ 420ms）：`Cmd+Q`（退出应用） |
| `Home` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：`Esc`（退出调度/弹窗）；双击：`Cmd+H`（隐藏当前应用）；长按（≥ 280ms）：调度中心（`Mission Control`） |
| `Menu` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：`Cmd+Tab`（最近双 App 往返）；双击：`Cmd+Shift+Tab`（逆向/轮切应用）；长按（≥ 260ms）：`Cmd+Space`（聚焦搜索 / Spotlight） |
| `Vol+` | `tap` / `doubleTap` / `hold (.continuous)` | 单击：`Ctrl+←`（左侧桌面空间/全屏窗）；双击：显示桌面（`os:showDesktop`）；按住（≥ 200ms）：120 Hz 平滑上滚（带 `CGScrollPhase` 避免 Mos 劫持） |
| `Vol-` | `tap` / `doubleTap` / `hold (.continuous)` | 单击：`Ctrl+→`（右侧桌面空间/全屏窗）；双击：应用窗口（`os:appExpose`）；按住（≥ 200ms）：120 Hz 平滑下滚 |
| `Voice` | `tap` / `doubleTap` / `hold (.continuous)` | 短按：双击 `fn`（免提语音开关）；双击：循环切换麦源；长按：按住 `fn`（按住说话，松手结束） |
| `TV` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：打开内置 **虚拟键盘工具 (`ToolID.virtualKeyboard`)**（工具内短按 `TV` 退出、长按 `TV` 下→上→左→右循环移位）；双击（200ms 窗）：打开内置 **D-Pad 快捷工具盘 (`ToolID.toolPalette`)**；长按（≥ 220ms）：打开内置 **应用切换工具 (`ToolID.appSwitcher`)**（保持 macOS 原生 `⌘Tab` 图标条开启，`←/→/↑/↓/音±/菜单` 选应用、`OK` 确认、`返回` 取消、`主页` 隐藏选中应用） |

### 5.2 `标签` 层（`.tab`：浏览器 / 终端 / IDE / 访达多标签与文档浏览）

| 物理键 | 手势 | 动作 |
| --- | --- | --- |
| `Power` | `tap` / `hold (.trigger)` | 单击切换至 `影音` 层 / 长按打开全屏 **总览 (`Overview`)** |
| `↑ / ↓ / ← / →` | `tap` / `hold (.continuous)` | 同 `窗口` 层（单击方向键 / 按住 120 Hz 平滑光标） |
| `OK` | `tap` / `doubleTap` / `hold (.trigger)` | 同 `窗口` 层（左键 / 回车 / 长按网格指针） |
| `Back` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：`Cmd+Shift+[`（上一标签）；双击：`Cmd+Shift+]`（下一标签）；长按（≥ 320ms）：`Cmd+W`（关闭当前标签） |
| `Home` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：`Cmd+[`（页面后退）；双击：`Cmd+]`（页面前进）；长按（≥ 280ms）：`Cmd+F`（页内查找） |
| `Menu` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：`Cmd+R`（刷新）；双击：`Cmd+T`（新建标签）；长按（≥ 260ms）：`Cmd+L`（聚焦地址栏） |
| `Vol+` | `tap` / `doubleTap` / `hold (.continuous)` | 单击：`Page Up`；双击：`Home`（回顶部）；按住（≥ 200ms）：120 Hz 平滑上滚 |
| `Vol-` | `tap` / `doubleTap` / `hold (.continuous)` | 单击：`Page Down`；双击：`End`（到底部）；按住（≥ 200ms）：120 Hz 平滑下滚 |
| `Voice` / `TV` | 同全局锚点 | 短按双击 `fn` / 双击切麦源 / 长按 `fn` 说话；`TV` 单击虚拟键盘 / 双击工具盘 / 长按（≥ 220ms）应用切换 |

### 5.3 `影音` 层（`.media`：视频、音乐与演示通用控制）

| 物理键 | 手势 | 动作 |
| --- | --- | --- |
| `Power` | `tap` / `hold (.trigger)` | 单击切回 `窗口` 层（无双击等待）/ 长按打开全屏 **总览 (`Overview`)** |
| `↑ / ↓` | `tap` / `hold (.continuous)` | 单击：方向键（`↑ / ↓`，播放器内音量或选集）；按住（≥ 180ms）：120 Hz 平滑滚屏（看评论区/简介） |
| `← / →` | `hold (.repeat, fireOnDown: true)` | 0ms 即触快退/快进（`← / →`，兼容 PPT 上/下一页），按住（≥ 240ms）90ms 连发 |
| `OK` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：`Space`（播放/暂停 / PPT 下一页）；双击：`F`（全屏切换）；长按（≥ 240ms）：打开内置 **网格指针工具** |
| `Back` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：`Esc`（退出全屏/弹窗/放映）；双击：`Cmd+[`（后退）；长按（≥ 320ms）：`Cmd+W`（关标签/窗口） |
| `Home` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：`M`（播放器静音）；双击：`C`（字幕开关）；长按（≥ 260ms）：系统全局静音（`NX_KEYTYPE_MUTE`） |
| `Menu` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：下一曲；双击：上一曲；长按（≥ 260ms）：全局播放/暂停（后台音乐不受焦点影响） |
| `Vol+ / Vol-` | `hold (.repeat, fireOnDown: true)` | 0ms 即触系统音量 `+ / -`（支持快速连按不误触静音），按住（≥ 240ms）80ms 连发调节 |
| `Voice` | `tap` / `doubleTap` / `hold (.continuous)` | 同全局锚点（短按双击 `fn` / 双击切换麦源 / 长按 `fn` 说话） |
| `TV` | `tap` / `doubleTap` / `hold (.trigger)` | 同全局锚点（单击 **虚拟键盘** / 双击 **工具盘** / 长按 ≥ 220ms **应用切换**） |

---

## 6. 内置网格指针工具 (`ToolID.gridPointer`)

- **裁剪拓扑**：默认 **6 级** `2×2` 四叉树（`GridLevelSpec`，`1/4096` ≈ `23×15 px`），通过 `GridPointerConfig.previewGroups = [3, 2, 1]` 分三组预览：
  1. 第 1～3 级：`8×8`（三箭头如 `←↑↓`）→ `4×4`（两箭头如 `↑↓`）→ `2×2`（单箭头）
  2. 第 4～5 级：`4×4`（两箭头如 `→←`）→ `2×2`（单箭头）
  3. 第 6 级：`2×2`（单箭头），末拍自动执行动作
- **视觉与接管键位**：与全屏总览共用 `OverlayTheme`（Clickey `#000000` 暗遮罩 + 层次线 + 矢量方向箭头 + 中心准星点 + 拖拽虚线预览）；进入/退出对称绑定为 **`OK` 长按（≥ 240ms）**，工具内 `↑↓←→` 0ms 裁剪、`OK` 短按点击、`返回` 撤销、`主页/音±` 切换 5 态点击动作（左/右/双击/仅移动/拖拽）、`菜单` 切外接显示器。

---

## 7. 内置虚拟键盘工具 (`ToolID.virtualKeyboard`)

- **进出与窗口层级**：全层 **`TV` 单击（松手即开）打开**；工具内 **`TV` 短按退出、`TV` 长按（≥ 240ms）按「下 → 上 → 左 → 右」循环移位并持久化记忆停靠位置（默认底部）**；采用非激活紧凑悬浮 `NSPanel`（`.statusBar` 层级），绝不抢夺当前输入框焦点，同时不遮挡微信/系统中文输入法候选词浮窗。
- **5 页 10×5 统一正交矩阵（`VirtualKeyboardPageSpec`，支持留白格自动跳过与中英文条件标点渲染，`Vol±` 短按循环切页，按 `输入 → 导航 → 符号 → 数字 → 系统` 排布）**：
  1. **`输入`**：顶排主键盘标准数字 **`1–0`**（`digit1–digit0`，直接支撑双拼重码选字与 `⌘1–9` 切标签）+ 完整 QWERTY（`R2C9` 为微软双拼 `;`）；随当前 macOS 输入法实时条件渲染中文标点（如 `；：，。《》？` 与数字排 Shift 标点 `！¥……（）`）。
  2. **`导航`**：紧邻 `输入` 页右侧——左 5×4 定制编辑导航（`Esc / PgUp / Del`、`` ` `` / `Home / PgDn / End / ⌫`、`Tab / ↑ / ↩`、`Space / ← ↓ → / Space`，支持 `⌘\`` 同应用切窗）+ 空列分隔 + 右侧高频编辑快捷键（`全选 / 复制 / 粘贴 / 剪切`、`撤销 / 重做 / 搜索 / 保存`、`聚焦 / 剪贴 / 中英`）。
  3. **`符号`**：单字符 ASCII 符号 + Row 3 专属 **7 颗成对自动置中宏**（`()` `[]` `{}` `<>` · `""` `''` `` `` ``，键入成对符号并自动左移光标置中，参考 `p31n`）；中文输入法下自动切换为中文标点键帽（如 `【】 / （） / 《》 / “” / ‘’ / 、 / ～`）。
  4. **`数字`**：居中 5×4 纯正 **macOS `Keypad` 小键盘**（全部 18 个 `kVK_ANSI_Keypad*` 硬件键码：`Clr / = / ⌤` + `p31n` `fn3_layer` 九宫格 `+ 7 8 9 *` / `- 4 5 6 /` / `0 1 2 3 .`）。
  5. **`系统`**：左 5×4 **`F1–F20`**（5 列排布）+ 右 5×4 原生 macOS 系统控制（`调度 / 桌面 / 窗览 / 应用 / 锁屏`、`截栏 / 截区 / 截窗 / 截全 / 强退`、`音- / 静音 / 音+ / 移位 / 切屏`、`上曲 / 播停 / 下曲 / 中英 / 退出`，移除无用亮度键）。
- **左右独立可叠加修饰键栏 + 物理长按快切**：5 页底行（Row 4）统一为 `左⌥ 左⌘ 左⇧ 左⌃ fn | 清饰 右⌃ 右⇧ 右⌘ 右⌥`（与 `Q–P` 逐列对齐），每颗独立三态循环 **`关 → 单次粘滞(单) → 锁定(锁) → 关`**，支持任意多修饰键叠加与跨页保留，敲击普通键后自动消耗粘滞态、保留锁定态，退出或断连自动清空；同时 **4 颗左修饰键直接映射至物理键长按（≥ 220ms，效果与选中键面完全一致并带角标提示）**：`返回` 长按切 **`左⌥`**、`主页` 长按切 **`左⌘`**、`音+` 长按切 **`左⇧`**、`音-` 长按切 **`左⌃`**。
- **智能跳空与物理高频直出**：`↑↓←→` 0ms 移 1 键（自动跳过留白格、纵移无死角），长按 ≥ 200ms 横向跳半行 / 纵向直达顶行或底行修饰栏（无回弹）；物理键短按 `返回` 退格、`主页` 空格、`菜单` 回车（均继承当前激活修饰键，如长按 `主页` 粘滞 `左⌘` 再短按 `主页` 直出 `⌘Space`），**`菜单` 长按（≥ 220ms）直接切换中英文输入法**。

---

## 7.5 内置 D-Pad 快捷工具盘 (`ToolID.toolPalette`) 与应用切换 (`ToolID.appSwitcher`)

- **D-Pad 快捷工具盘 (`ToolID.toolPalette`)**：全层 `TV` 双击（200ms 消歧窗）或总览直启；非激活居中分组卡片面板，默认内置 `系统 / 窗口 / 常用应用 / 音画与输入` 4 组共 27 张卡片，支持 `↑↓←→` 网格导航与列记忆、`Vol±` 切组、`OK` 执行（可按卡片配置执行后自动关闭或保持打开并支持按住连发如音量/亮度/空间）、`主页` 强制保持打开批量触发、`菜单` 切屏与 `返回`/`TV` 关闭；在 `config.jsonc` 与 GUI 设置中全量可编辑并支持一键预览真实悬浮面板。
- **原生 `⌘Tab` 应用切换 (`ToolID.appSwitcher`)**：全层 `TV` 长按（≥ 220ms）打开并保持 macOS 原生 `⌘Tab` 图标条（配底部轻提示条显示自定义工具名与图标），支持 `↑↓←→/音±/菜单` 按住连发选择、`OK` 确认切入、`主页` 隐藏选中应用（`⌘H`）、`返回` 取消，断连/休眠/超时/电源切层自动发送 `Esc` 并释放 `⌘` 杜绝卡键。

---

## 8. 构建、签名与安装

- **持久化签名与安装**：运行 `./scripts/setup-codesign.sh` 生成本机 10 年期自签证书 `Keymote Local Dev`，随后用 `./scripts/build-app.sh --install --launch` 自动跑 102 项单测、release 编译、打包 `Icons/*.svg` / `Localization/{en,zh-Hans}.json` 与 `{en,zh-Hans}.lproj/InfoPlist.strings`、生成 `AppIcon.icns`、固定 Designated Requirement 签名、运行打包自检（含品牌与 13 键图标资源及本地化词典完整性校验）并覆盖安装到 `/Applications/Keymote.app`，跨版本重编不掉 TCC 权限；可选执行 `./scripts/install-mic-driver.sh` 安装 MIT 虚拟麦驱动 `KeymoteMic.driver`。

---

## 9. 长期演进边界：外部用户配置与多端（macOS / Windows / Linux）预留

> **阶段纪律**：当前处于 macOS 单端正式版打磨阶段（Phase 1–2 已全部落地），不提前为了跨端重写引擎；外部 JSONC 配置体系、原生三组可展开 7 入口 GUI 设置窗口与分类图标自定义均已完备，跨端抽象（Phase 3 暂缓）继续守住 `KeymoteCore` 零平台依赖与 `Action` 分类清晰即可。

### 9.1 外部声明式用户配置与原生 GUI 设置窗口（Phase 2 已落地，详见 [config-spec.md](config-spec.md)）

1. **顶层配置收口 (`KeymoteProfile`)**：✅ 已将 `Keymap`、`MotionConfig`、`HUDConfig`、`VirtualKeyboardConfig`、`GridPointerConfig`、`ToolPaletteConfig`、`AppSwitcherConfig`、`toolFallbackKeys` 与 `VoiceTimingConfig` 收口为带 `schemaVersion` 的统一顶层对象。
2. **预设 + 增量覆盖（Preset + Override/Patch）**：✅ 已支持 `extends: "builtin:default" | "none"`、声明式共享模板 `templates` 与单键 `null` 禁用，官方默认预设升级零合并冲突。
3. **人类可读扁平 DSL + JSON Schema + CLI 校验 + 增量 Diff 写回**：✅ 已提供零三方依赖 JSONC 扁平语法、自动导出 `keymote.schema.json`、字段路径级 `ProfileValidator`、`ProfilePatchEncoder` 最小增量 Diff 写回，以及 `--validate-config [path] [--json]` / `--print-schema` 无头 CLI（兼顾 AI Agent 与 GUI 双向编辑）。
4. **原生 CrAnE GUI 设置窗口**：✅ 已落地三组可展开 7 入口架构（可展开「按键与层」与「工具」直达四大工具全量可视化编辑器、应用规则、手感与时序、语音、通用与外观、配置与安全），支持层与工具名称/图标自定义、总览 `菜单` 键深链定位、280ms 防抖自动保存、50 步撤销重做、手写注释/模板首次覆盖自动备份、交互式 `RC003` 纸面选键画布与物理键防误触拾取、左右纯修饰快捷键录制、自定义令牌悬浮滚动条及开窗进入 Dock / `⌘Tab`。
5. **外部配置安全边界**：✅ 已为 `OSAction.runCommand` 建立默认关闭的授权开关、审计清单、拦截 HUD 提示与非阻塞并发执行。

### 9.2 多端（macOS / Windows / Linux）演进预留（Phase 3 远期暂缓）

| 维度 | 当前 v0.16.0 (macOS) | 跨端抽象演进方向 |
| --- | --- | --- |
| **核心引擎与协议** | `KeymoteCore`（纯 Swift `Foundation`，含纯 JSON 国际化引擎、集中分类图标库与 79 项核心单测） | 死守零平台依赖与单向 `Input → (Effects, Snapshot)` 协议；未来既可「共享配置协议与词典 + 各端原生薄宿主」，也可将纯逻辑内核按单测一比一迁至 Rust |
| **修饰键语义** | 底层显式区分左右 `leftCommand / leftOption / ...`；`KeyChordDSL` 已支持逻辑主修饰键 **`primary`**（macOS → `⌘`）与 `super/meta/alt` 别名 | Win/Linux 宿主直接将配置中的 `primary` 映射至 `leftControl`，实现同一份快捷键配置跨系统复用 |
| **前台应用匹配** | `AppLayerRule.bundleIDs`（macOS 专属） | 抽象为跨端 `AppMatcher`（支持 `bundleID` / 进程名 `exe` / Linux `wmClass` / 窗口标题正则） |
| **原生系统动作** | `OSAction`（macOS 经 `NSWorkspace` LaunchServices + Carbon TIS 调用，满足 macOS 27 AMFI Launch Constraints） | 维持与快捷键解耦的语义化 `OSAction`（桌面/窗口总览/应用启动/截屏/输入法切换），由各端驱动映射到系统原生能力（Win `Win+Tab`/TSF，Linux Wayland·X11 IPC/Fcitx5·IBus） |
| **设备硬件描述** | `KeyID` 已解耦为开放字符串，`RC003HardwareSpec` 与总览坐标暂内置 | 后续外置为 `DeviceProfile`（键位 ID + HID Usage + 总览面板坐标），零改引擎即可兼容其他遥控器或单手小键盘 |
| **底层 HID 采集差异** | macOS：`IOHIDDevice + hidutil UserKeyMapping`（稳且无驱动） | Windows：需应对系统 `kbdhid` 拦截（`Raw Input` 按设备句柄区分遥控器 + 低级钩子/过滤驱动）；Linux：`evdev EVIOCGRAB + uinput`（但需按 Wayland 合成器适配无焦点透明浮窗与前台窗口感知） |
