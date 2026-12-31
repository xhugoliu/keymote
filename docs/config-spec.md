# Keymote 外部声明式配置与热重载规范

> 状态：**活跃设计规范（2026-12-31 同步，`v0.15.0` 3 层默认预设 + 四大内置交互工具 + 内置浏览器/影音一次性自动切层 + 5 方位 HUD 胶囊 + 层与四大工具自定义名称/图标 + 原生 CrAnE 三组可展开设置窗口与增量 Diff 写回 + 中英双语国际化）**，作为 Keymote 外部声明式 JSONC 配置文件、增量预设合并与差分写回、JSON Schema 校验、父目录级热重载、CLI 校验与外部命令安全边界的唯一技术规范。  
> **1.0.0 前打磨策略**：当前处于 `0.x.y` 正式版前打磨期，优先保持 Schema 与扁平 DSL 简洁一致，不保留历史配置兼容别名或迁移提示，始终以最新 `keymote.schema.json` 与本文档为准。  
> 配套架构基线见 [v1-architecture-spec.md](v1-architecture-spec.md) 与 [voice-mic-spec.md](voice-mic-spec.md)；硬件边界严格遵循 [hardware-dossier.md](hardware-dossier.md)（严格 `1KRO`、`RC003` 13 键、ATVV HTT-only）。

---

## 1. 设计目标与已拍板决策

1. **零三方依赖 + 编辑器智能补全**：配置文件采用 **`JSONC`**（支持 `//` 行注释、`/* ... */` 块注释及尾逗号），纯 Swift 6 零外部包解析；App 自动导出伴生 **`keymote.schema.json`**（固定英文描述以保证跨编辑器与 AI Agent 确定性），在 VS Code / Cursor / Zed 中开箱获得键名补全、动作枚举提示与实时校验；解析/语义报错与首次生成的起始模板注释随当前界面语言自动本地化。
2. **契合 dotfiles 的落点路径**：默认读取 `~/.config/keymote/config.jsonc`，支持环境变量 `KEYMOTE_CONFIG` 覆盖；伴生 Schema 自动维护在同目录 `keymote.schema.json`。未创建配置文件时静默运行内置默认预设，不主动污染用户目录。
3. **预设 + 增量覆盖（Preset + Override）**：默认 `extends: "builtin:default"`，用户只需写差异项即可定制，官方升级默认键位与工具时零冲突自动继承；需要从零自建时可显式写 `extends: "none"`。支持声明式公共键模板 `templates`，加载期静态展开，保持引擎运行时“单层独立、无隐式穿透”语义。
4. **声明式配置与运行态偏好静动分离**：
   - **配置文件** 负责静态声明：层与 13 键绑定、共享模板、`appRules`、`timing`、指针/滚轮速度曲线、`toolFallbackKeys`、语音热键与会话高级时序参数、工具基础参数；
   - **`UserDefaults`** 负责运行态高频切换与本机界面偏好：当前语音麦源（`selectedSource`）、路由模式（`routingMode`）、遥控器增益（`remoteMicGainPercent`）、虚拟键盘停靠位置记忆（默认 `bottom`）、外部命令授权开关及界面语言偏好（`keymote.ui.language.v1`：`system` / `zh-Hans` / `en`，严格兜底英文）。内置预设层名（`"Window"` / `"Tab"` / `"Media"`）与 OSK 默认标签统一以规范英文存储并在展示时动态本地化，**切换界面语言与热重载绝不会在 `config.jsonc` 产生任何虚假 Diff，也不会覆盖用户刚切换好的麦源与虚拟键盘位置（除非配置显式修改 `initialDockPosition`）。**
5. **全量可配置（AI Agent + 原生 GUI 双消费者共用单一真值源）**：整份 `KeymoteProfile`（含主层/自定义层、`appRules`、时序、速度曲线、语音热键与时序、`tools.gridPointer.levels` 自定义拓扑、`tools.virtualKeyboard.pages` / `pageOrder` 单格增量补丁与整页矩阵）已 100% 开放并支持无损导出回读；GUI 设置窗口通过 `ProfilePatchEncoder` 仅将相对 `builtin:default` 的最小差异写回 `config.jsonc`（无损保留手写的虚拟键盘单格补丁与网格拓扑），并辅以 `--validate-config [path] [--json]` 与 `--print-schema` 无头 CLI 便于 AI Agent 闭环校验。
6. **命令安全边界**：外部配置中的 `runCommand` 默认受菜单栏「允许执行外部命令」总开关保护（默认关闭），开启前拦截执行并给出清晰引导，同时不阻断配置文件内其他正常键位。
7. **多层与按需层体验**：仅 `layerOrder` 显式列出的层参与 `Power` 单击循环；App 专属层与 `&osl` 前缀层归为按需层不污染主循环；菜单栏超过 3 层自动切为紧凑下拉选择器；临时前缀层犹豫提示暂沿用全屏总览。

---

## 2. 文件路径、生命周期与热重载管线

```mermaid
flowchart LR
  File["~/.config/keymote/config.jsonc
(或 KEYMOTE_CONFIG)"] --> Watch["ConfigFileWatcher
监听父目录 · 200ms 防抖 · SHA256 去重"]
  Watch --> Strip["JSONC 预处理
剥注释/尾逗号 · 保留行列映射"]
  Strip --> Decode["ProfileCodec
扁平 DSL -> ConfigDocument"]
  Decode --> Merge["ProfileMerger
builtin:default + templates + 增量合并"]
  Merge --> Validate["ProfileValidator
字段路径级 Error / Warning"]
  Validate -- "有 Error" --> Keep["保持 Last-Known-Good
菜单栏显示错误 + HUD 轻警告"]
  Validate -- "通过" --> Apply["KeymoteRuntime 原子切换
关工具 · 清按键/修饰 · 更新引擎与工具
保留 UserDefaults 麦源 · HUD 提示重载"]
```

### 2.1 文件解析顺序与首次初始化
1. 若设置了环境变量 `KEYMOTE_CONFIG` 且非空，使用其展开路径（支持 `~`）；否则使用 `~/.config/keymote/config.jsonc`。
2. **文件不存在时**：静默运行 `KeymoteProfile.builtinDefault()`，菜单栏配置状态显示 `内置默认`。
3. **首次点击菜单栏「打开配置文件」**：
   - 自动创建父目录 `~/.config/keymote/`；
   - 写入最新版本的 `keymote.schema.json`；
   - 若目标配置文件尚不存在，按当前界面语言写入最小增量覆盖模板（`ProfileCodec.starterTemplateJSONC(for:)`，含 `$schema` 相对引用与简短注释，不破坏任何默认键位）；
   - 使用系统默认编辑器打开配置文件。
4. **Schema 同步**：每次 App 启动或热重载且配置目录存在时，自动比对并刷新同目录 `keymote.schema.json`，确保编辑器补全始终与当前版本一致。
5. **配置文件被删除/移走时**：自动平滑回退到内置默认预设，并弹出 HUD 轻提示 `配置文件已移除 · 已恢复内置默认`。

### 2.2 原子保存兼容的目录级监听
- 主流编辑器（VS Code、Zed、Vim/Neovim、TextEdit）保存时普遍采用「写临时文件 → `rename` 替换」模式，会改变目标文件 inode，导致监听单个文件描述符在首次保存后失效。
- `ConfigFileWatcher` 统一监听**父目录**的 `DispatchSourceFileSystemObject` 事件（`.write` / `.rename` / `.delete` / `.attrib`），触发后执行 **200 ms 防抖**，随后读取目标路径内容并计算 SHA256；仅当内容哈希或存在状态真实变化时才触发重载管线。

---

## 3. 顶层数据结构收口（`KeymoteProfile`）

为解决当前配置分散在 `Keymap`、`GridPointerConfig`、`VirtualKeyboardConfig`、`toolFallbackKeys` 与 `VoiceMicConfig` 的问题，在 `KeymoteCore` 收口单一值类型 **`KeymoteProfile`**：

```swift
public struct VoiceTimingConfig: Codable, Equatable, Hashable, Sendable {
    public var fallbackToSystemWhenUnavailable: Bool  // default: true
    public var commitGraceMs: Int                     // default: 250
    public var drainTimeoutMs: Int                    // default: 350
    public var preRollMaxMs: Int                      // default: 1500
}

public struct MotionConfig: Codable, Equatable, Hashable, Sendable {
    public var pointer: PointerSpeedProfile           // default: .default
    public var scroll: ScrollSpeedProfile             // default: .default
}

public struct KeymoteProfile: Codable, Equatable, Sendable {
    public var schemaVersion: Int                     // current: 1
    public var keymap: Keymap
    public var motion: MotionConfig
    public var hud: HUDConfig
    public var toolFallbackKeys: [ToolID: Set<KeyID>]
    public var gridPointer: GridPointerConfig
    public var virtualKeyboard: VirtualKeyboardConfig
    public var toolPalette: ToolPaletteConfig
    public var appSwitcher: AppSwitcherConfig
    public var voiceTiming: VoiceTimingConfig
}
```

### 3.1 同时补齐的基础模型修正
- **`CodingKeyRepresentable`**：为 `KeyID`、`LayerID`、`ToolID` 补充 `CodingKeyRepresentable` 一致性，使所有内部 `Dictionary` 均序列化为标准 JSON 对象而非交替数组。
- **循环层 vs 全量层拆分**：在 `Keymap` 中区分：
  - `cycleLayerIDs`：严格按 `layerOrder` 中存在的有效层顺序返回（仅当 `layerOrder` 为空时回退至全部层），供 `cycleLayer(step:)` 使用；
  - `allOrderedLayerIDs`：`cycleLayerIDs` 排前，未列入 `layerOrder` 的按需层（App 专属层 / 前缀层）按 ID 排序跟在后面，供总览 `Overview` 与菜单栏展示。
- **运行时可热更新**：
  - `KeymoteEngine` 新增 `.reloadProfile(KeymoteProfile, atNs:)`（保留 `.reloadKeymap` 兼容旧单测），同时更新 `keymap`、`toolFallbackKeys` 与动态重算的 `toolReferences`（如用户修改网格指针/虚拟键盘快捷键后，总览对应工具页自动刷新）；
  - `GridPointerController` 与 `VirtualKeyboardController` 的 `config` 改为可变属性并暴露 `updateConfig(_:)`，每次打开工具使用最新配置；
  - `VoiceSessionCoordinator` 新增 `applyTimingConfig(_:)`，仅更新静态时序/回退参数，**绝不触碰** `selectedSource`、`routingMode` 与 `remoteMicGainPercent`。

---

## 4. 外部 JSONC 扁平 DSL 规范

外部配置文件遵循「**人类友好扁平语法**」，由 `KeymoteCore` 内的 `ProfileCodec` 编解码为领域模型，不暴露 Swift 关联值枚举的 `_0` 深层嵌套。

### 4.1 顶层字段总览

| 字段 | 类型 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `$schema` | `string` | `"./keymote.schema.json"` | 供编辑器加载补全与校验，运行时忽略 |
| `schemaVersion` | `int` | `1` | 架构主版本，目前固定为 `1` |
| `extends` | `"builtin:default" \| "none"` | `"builtin:default"` | 是否以内置默认预设为底座增量覆盖 |
| `baseLayer` | `string` | `"window"` | 默认底座层 ID（`builtin:default` 为 `"window"`，`extends: "none"` 默认回退 `"base"`） |
| `layerOrder` | `string[]` | `["window", "tab", "media"]` | `Power` 单击循环与菜单栏主序；未列入此数组的层为按需层（App / 前缀） |
| `timing` | `object` | 见 4.6 | 全局手势与 30 秒无操作退出阈值（局部覆盖） |
| `motion` | `object` | 见 4.6 | 全局指针与平滑滚轮默认速度曲线（局部覆盖，未单配曲线的按键自动继承） |
| `hud` | `object` | `{ "pillPosition": "bottom" }` | 悬浮状态胶囊位置（`top` / `bottom` / `left` / `right` / `center`，默认底部） |
| `templates` | `{ [name]: { [KeyID]: KeyBehavior \| null } }` | `{}` | 声明式跨层共享键模板（加载期静态展开） |
| `layers` | `{ [LayerID]: LayerPatch \| null }` | `{}` | 层的增量覆盖、新增或删除（支持 `name` / `icon` / `accentHex` / `replace` / `useTemplates` / `bindings`；设为 `null` 删除内置层） |
| `appRulesMode` | `"replace" \| "prepend" \| "append"` | `"replace"` | `appRules` 与内置浏览器/影音规则的合并方式（传 `"appRules": []` 可关闭默认自动切层） |
| `appRules` | `AppRule[]` | 内置浏览器→`tab`、影音→`media` | 前台应用一次性自动切层规则（靠前优先；切入命中应用触发一次，未命中维持原选中层，下次再进入命中应用重触发） |
| `toolFallbackKeys` | `{ [ToolID]: KeyID[] }` | `{ gridPointer: ["power","voice"], virtualKeyboard: ["power","voice"], toolPalette: ["power","voice"], appSwitcher: ["power"] }` | 工具接管期间回退到底座层的物理键（`appSwitcher` 刻意不回退 `voice` 以防干扰按住的 `⌘`） |
| `voice` | `object` | 见 4.7 | 语音会话高级时序与不可用回退策略（不含运行态麦源） |
| `tools` | `object` | 见 4.8 | 四大内置工具全量参数与外观覆盖（`gridPointer` / `virtualKeyboard` / `toolPalette` / `appSwitcher`，均支持 `name` / `icon`） |

### 4.2 键位组合字符串语法（`KeyChord`）

使用 `+` 拼接（解析不区分大小写，标准输出为小写）：

- **显式左右修饰键**（支持纯修饰键组合，如微信输入法热键）：
  - `lctrl` / `rctrl`（别名 `leftControl` / `rightControl`）
  - `lshift` / `rshift`（别名 `leftShift` / `rightShift`）
  - `lopt` / `ropt`（别名 `lalt` / `ralt` / `leftOption` / `rightOption`）
  - `lcmd` / `rcmd`（别名 `lmeta` / `rmeta` / `lsuper` / `rsuper` / `leftCommand` / `rightCommand`）
  - `fn`
- **便捷修饰键与跨端预留别名**（macOS 下解析为左侧硬件修饰键）：
  - `primary` → macOS 解析为 `leftCommand`（为 Phase 3 Win/Linux 映射至 `leftControl` 预留）
  - `cmd` / `meta` / `super` → `leftCommand`；`ctrl` → `leftControl`；`shift` → `leftShift`；`opt` / `alt` → `leftOption`
- **主按键名**（与 `KeyboardKey` 一一对应）：
  - 字母 `a`–`z`、主键盘数字 `0`–`9`（或 `digit0`–`digit9`）
  - 控制/导航：`return`（别名 `enter`）、`escape`（`esc`）、`tab`、`space`、`delete`（`backspace`）、`forwardDelete`（`del`）、`up`、`down`、`left`、`right`、`home`、`end`、`pageUp`（`pgup`）、`pageDown`（`pgdn`）
  - 标点：`leftBracket`（`[`）、`rightBracket`（`]`）、`minus`（`-`）、`equal`（`=`）、`comma`（`,`）、`period`（`.`）、`slash`（`/`）、`backslash`（`\`）、`semicolon`（`;`）、`quote`（`'`）、`grave`（`` ` ``）
  - 功能键：`f1`–`f20`
  - 小键盘：`kp0`–`kp9`、`kpDecimal`、`kpPlus`、`kpMinus`、`kpMultiply`、`kpDivide`、`kpEquals`、`kpClear`、`kpEnter`（亦接受 `keypad*` 全名；规避符号 `+` 与分隔符冲突）
- **示例**：`"lcmd+w"`、`"primary+["`、`"lctrl+lshift+lcmd"`（纯左修饰）、`"rctrl+rshift+rcmd"`（纯右修饰）、`"space"`。

### 4.3 离散动作语法（`Action`：字符串简写 + 扁平对象双形态）

所有接收 `Action` 的位置均同时接受 **字符串简写** 或 **带 `type` 字段的扁平对象**：

| 分类 | 字符串简写示例 | 完整扁平对象形态 |
| --- | --- | --- |
| **Input · 键位** | `"key:cmd+w"` / `"key:space"` | `{ "type": "key", "chord": "lcmd+w" }` |
| **Input · 鼠标** | `"mouse:left"` / `"mouse:right"` / `"mouse:middle"` | `{ "type": "mouse", "button": "left" }` |
| **Input · 离散滚轮** | — | `{ "type": "scroll", "direction": "down", "pixels": 120 }` |
| **Input · 媒体键** | `"media:nextTrack"` / `"media:volumeUp"` / `"media:mute"` | `{ "type": "media", "key": "playPause" }` |
| **OS · 系统原生** | `"os:missionControl"` / `"os:showDesktop"` / `"os:appExpose"` / `"os:launchpad"` / `"os:screenshotToolbar"` / `"os:switchInputSource"` / `"os:cycleVoiceMicSource"` | `{ "type": "os", "name": "missionControl" }` |
| **OS · 语音开关** | `"voiceToggle:fn*2"` / `"voiceToggle:lctrl+lshift+lcmd"` | `{ "type": "voiceToggle", "chord": "fn", "tapCount": 2 }` |
| **OS · 指定麦源** | `"setVoiceMic:systemDefault"` / `"setVoiceMic:remoteMic"` | `{ "type": "setVoiceMic", "source": "remoteMic" }` 或 `{ "type": "setVoiceMic", "deviceUID": "...", "deviceName": "..." }` |
| **OS · 激活应用** | `"app:com.apple.Safari"` | `{ "type": "activateApp", "bundleID": "com.apple.Safari" }` |
| **OS · 外部命令** | — | `{ "type": "runCommand", "executable": "/usr/local/bin/filmwmctl", "arguments": ["focus", "left"], "label": "左窗" }` |
| **Engine · 切/回层** | `"layer:media"`（`setLayer`） / `"toggleLayer:media"` | `{ "type": "setLayer", "layer": "media" }` / `{ "type": "toggleLayer", "layer": "media" }` |
| **Engine · 循环/复位** | `"cycleLayer:next"` / `"cycleLayer:prev"` / `"resetLayer"` / `"overview"` / `"resetAll"` | `{ "type": "cycleLayer", "step": 1 }` / `{ "type": "resetLayer" }` / `{ "type": "toggleOverview" }` / `{ "type": "resetAll" }` |
| **Engine · 临时前缀** | `"transient:window"` / `"popTransient"` | `{ "type": "pushTransient", "layer": "window", "timeoutMs": 1500 }` / `{ "type": "popTransient" }` |
| **Engine · 工具** | `"tool:gridPointer"` / `"tool:virtualKeyboard"` / `"tool:appSwitcher"` | `{ "type": "openTool", "tool": "appSwitcher" }` |
| **Macro · 序列宏** | — | `{ "type": "macro", "label": "聚焦地址栏", "defaultDelayMs": 20, "steps": ["app:com.apple.Safari", { "delayMs": 80 }, "key:cmd+l"] }` |

> `macro.steps` 中的每一步支持任意 `Input` / `OS` 动作（简写或对象）以及 `{ "delayMs": 80 }` 延时步；不支持嵌套 `macro` 或 `engine` 动作（与 `MacroStep` 模型一致，从结构上杜绝递归环路）。

### 4.4 单键绑定（`KeyBehavior`）与长按模式（`HoldAction`）

```jsonc
{
  "tap": "mouse:left",             // 可选：单击 Action
  "doubleTap": "key:return",       // 可选：双击 Action
  "hold": "tool:gridPointer",      // 可选：长按（trigger / repeat / continuous）
  "holdMs": 240,                   // 可选：单键覆盖 holdMs
  "doubleTapWindowMs": 200,        // 可选：单键覆盖 doubleTapWindowMs
  "label": "左键/回车"              // 可选：HUD / 总览自定义短标题
}
```

`hold` 支持 3 种形态：
1. **单次触发 (`trigger`)**：直接填写任意 `Action`（简写或对象），例如 `"hold": "tool:gridPointer"`，也可显式写 `{ "mode": "trigger", "action": "key:cmd+w" }`。
2. **按住连发 (`repeat`)**：`{ "mode": "repeat", "action": "key:left", "fireOnDown": true, "delayMs": 240, "intervalMs": 90 }`（`fireOnDown` 默认 `true`，`delayMs`/`intervalMs` 省略时继承全局 `timing`）。
3. **持续状态 (`continuous`)**：
   - 简写：`"movePointer:up"` / `"smoothScroll:down"` / `"voicePTT:rctrl+rshift+rcmd"` / `"holdChord:lcmd+lshift"` / `"peekOverview"`；
   - 对象（需要自定义单键速度曲线时）：
     - `{ "mode": "continuous", "type": "movePointer", "direction": "up", "profile": { "maxSpeedPtPerSec": 1500 } }`
     - `{ "mode": "continuous", "type": "smoothScroll", "direction": "down", "profile": { "invertDirection": true } }`
     - `{ "mode": "continuous", "type": "voicePushToTalk", "chord": "rctrl+rshift+rcmd" }`
     - `{ "mode": "continuous", "type": "holdChord", "chord": "..." }`
     - `{ "mode": "continuous", "type": "peekOverview" }`

> 未指定单键 `profile` 的 `movePointer` / `smoothScroll` 在合并期自动继承顶层 `motion.pointer` / `motion.scroll`。

### 4.5 预设合并与公共模板展开规则

1. **底座初始化**：`extends == "builtin:default"` 时加载内置 3 层（`window` / `tab` / `media`，`baseLayer = "window"`）+ 默认 `timing`/`motion`/`tools`/`toolFallbackKeys`/`voice`；`extends == "none"` 时 `layers` 初始为空字典（其余全局参数仍以安全默认值初始化）。
2. **逐层合并 (`layers[layerID]`)**：
   - `null`：删除该层（不允许删除 `baseLayer`）；
   - `replace: true`：丢弃底座中该层的所有原按键绑定；
   - `useTemplates: ["t1", "t2"]`：按数组顺序把 `templates["t1"]`、`templates["t2"]` 中的键值依次叠加；模板中某键为 `null` 时移除该键；
   - `bindings`：按 `KeyID` 覆盖合并；某键为 `null` 表示显式清空该键（不执行任何动作）。
   - **合并优先级**：`底座原键` < `useTemplates`（按序） < `本层 bindings`。
   - **注意**：单个 `KeyID` 内的 `KeyBehavior` 采用**整键替换**（覆盖 `ok` 键时按新对象生效，避免与底座旧 `doubleTap`/`hold` 残留混叠造成意外误触）。
3. **`layerOrder` 合并**：
   - 用户未写 `layerOrder` 时，沿用底座顺序并自动剔除已被删掉的层；
   - 用户显式指定 `layerOrder` 时，完全按用户数组作为 `Power` 单击循环顺序；
   - 新增层若希望加入 `Power` 循环，需写入 `layerOrder`；若仅用于 `appRules` 或 `pushTransient`，**不要**写入 `layerOrder` 即可保持为按需层。

### 4.6 全局 `timing` 与 `motion`（局部覆盖）

```jsonc
"timing": {
  "holdMs": 240,
  "doubleTapWindowMs": 230,
  "repeatDelayMs": 220,
  "repeatIntervalMs": 65,
  "transientTimeoutMs": 1500,
  "prefixHintDelayMs": 180,
  "overlayIdleTimeoutMs": 30000    // 0 表示关闭无操作自动退出
},
"motion": {
  "pointer": {
    "initialNudgePt": 4.0,
    "startSpeedPtPerSec": 220.0,
    "maxSpeedPtPerSec": 1200.0,
    "rampDurationSec": 0.50,
    "accelerationExponent": 1.5
  },
  "scroll": {
    "initialNudgePx": 16.0,
    "startSpeedPxPerSec": 320.0,
    "maxSpeedPxPerSec": 1100.0,
    "rampDurationSec": 0.45,
    "accelerationExponent": 1.2,
    "invertDirection": false
  }
}
```

### 4.7 `voice`（静态会话时序，不覆盖运行态麦源）

```jsonc
"voice": {
  "fallbackToSystemWhenUnavailable": true,
  "commitGraceMs": 250,
  "drainTimeoutMs": 350,
  "preRollMaxMs": 1500
}
```

> 若要更换第三方语音输入法快捷键（例如从微信输入法改为 Typeless / macOS 听写），直接在 `templates` 或 `layers.<id>.bindings.voice` 中修改 `voiceToggle` / `voicePTT` 即可，所有层共用时通过 `templates` 改一处全局生效。

### 4.8 `tools` 全量配置（四大内置工具）

四大内置工具均支持可选外观覆写字段 **`name`**（`string | null`，留空或 `null` 时使用内置双语默认名）与 **`icon`**（`string | null`，SF Symbol 名称，留空或 `null` 时使用 `KeymoteIconCatalog` 内置默认图标）：

- **`tools.gridPointer`**：
  - 外观：`name`、`icon`
  - 拓扑与分级：`levels`（`single` 单步或 `combo` 两步 `stage0`/`stage1`，每阶段配 `rows`/`cols`/`keys`/`labels`）、`previewGroups`（如 `[3, 2, 1]`）、`actionCycle`（`["left", "right", "doubleLeft", "moveOnly", "drag"]`）、`showGrid`、`showDiagonals`
  - 键位与阈值：`directClickKey`、`directClickHoldCancelMs`、`undoKey`、`cancelKey`、`switchActionKey`、`nextActionAltKey`、`prevActionAltKey`、`nextMonitorKey`
- **`tools.virtualKeyboard`**：
  - 外观：`name`、`icon`
  - 页面与逐格布局：
    - `pageOrder`（页面显示顺序，内置页 ID 为 `input` / `nav` / `symbols` / `keypad` / `system`）；
    - `pages`（同时支持 **对象增量补丁形态** 与 **完整页面数组形态**）：
      - 隐藏内置页：`"keypad": null`；
      - 单格增量补丁：`"system": { "cells": { "r0c9": { "label": "左窗", "action": ... }, "3,8": null } }`（支持 `"r<row>c<col>"` 或 `"<row>,<col>"` 坐标，其余 49 格自动继承）；
      - 新增/替换整页：用二维行矩阵 `grid: [[Cell | null]]`（或扁平 `cells` + `rows` + `cols`），10 列布局可设 `"includeModifierRow": true` 自动追加共享左右修饰键栏；自定义行列数自动适配悬浮面板尺寸；
      - 单元格字段：`label` / `shiftedLabel` / `chineseLabel` / `chineseShiftedLabel` + `action`（含可选 `absorbsModifiers`）或 `control`（`empty` / `clearModifiers` / `cycleDockPosition` / `switchMonitor` / `dismiss` / `modifier:<mod>`）。
  - 位置与初始光标：`initialDockPosition`（`"bottom" | "top" | "left" | "right"`）、`initialRow`、`initialCol`
  - 阈值：`directionHoldJumpMs`、`okRepeatDelayMs`、`okRepeatIntervalMs`、`physicalHoldMs`、`closeHoldDockMs`
  - 物理键与长按左修饰：`closeKey`、`confirmKey`、`backspaceKey`、`spaceKey`、`returnKey`、`prevPageKey`、`nextPageKey`、`backHoldModifier`、`homeHoldModifier`、`prevPageHoldModifier`、`nextPageHoldModifier`
- **`tools.toolPalette`**：
  - 外观：`name`、`icon`
  - 分组与卡片：`pageOrder`（分组顺序，内置分组 ID 为 `system` / `window` / `apps` / `audio`）、`pages`（支持对象增量覆盖/设 `null` 隐藏内置组/新增组，或完整数组；每组含 `name`、`columns` (`1..5`)、`items` 卡片列表，每张卡片含 `id`、`title`、`subtitle`、`symbolName`、`action`、`dismissAfterTrigger`）
  - 会话与控制键：`rememberLastSelection`、`confirmKey`、`keepOpenTriggerKey`、`closeKey`、`altCloseKey`、`prevPageKey`、`nextPageKey`、`nextMonitorKey`、`repeatDelayMs`、`repeatIntervalMs`
- **`tools.appSwitcher`**：
  - 外观：`name`、`icon`
  - 连发节奏：`repeatDelayMs`（默认 `240`）、`repeatIntervalMs`（默认 `110`）

### 4.9 无头 CLI 校验与 Schema 输出（面向 AI Agent 与自动化）

```sh
# 校验默认路径（KEYMOTE_CONFIG 或 ~/.config/keymote/config.jsonc）或指定文件
/Applications/Keymote.app/Contents/MacOS/Keymote --validate-config [path] [--json]

# 直接向标准输出打印当前版本完整 keymote.schema.json
/Applications/Keymote.app/Contents/MacOS/Keymote --print-schema
```

- 校验通过返回退出码 `0`，存在语法/语义错误或显式路径不存在时返回 `1`；`--json` 模式输出结构化 `valid` / `errors` / `warnings` / 层与工具统计。

---

## 5. 语义校验、安全回滚与命令护栏

### 5.1 `ProfileValidator` 校验矩阵

校验在后台线程纯函数执行，产出带 JSON 路径（如 `layers.safari.bindings.ok.hold`）的诊断列表：

| 级别 | 触发条件 | 运行时行为 |
| --- | --- | --- |
| **Error**（阻断） | JSONC 语法错误（带行/列号）；不支持的 `schemaVersion`；无法解析的 `KeyChord` / `Action`；`baseLayer` 不存在；删除了 `baseLayer`；`layerOrder` / `appRules` / `setLayer` / `toggleLayer` / `pushTransient` 引用了不存在的层；未知 `ToolID`；引用了不存在的 `template`；非法数值（如负阈值、`maxSpeed < startSpeed`、`rampDurationSec <= 0`、`actionCycle` 为空、`virtualKeyboard.initialRow/Col` 越界） | **拒绝生效，严格保持上一份有效配置（Last-Known-Good）**；菜单栏展示首条报错摘要 + 完整错误数；HUD 闪现轻警告 `配置有误 · 已保留旧版` |
| **Warning**（放行） | 绑定了非 RC003 标准 `KeyID`（预留多硬件）；`gridPointer.previewGroups` 之和与默认 6 级不相等；安全可达性提醒（所有主循环层均无 `toggleOverview`，或存在 2+ 个主循环层却有层无法切出）；检测到 `runCommand` 但外部命令开关当前为关闭 | **正常热重载生效**；菜单栏提示温和告警信息，不打断使用 |

### 5.2 运行时原子切换闭环
校验通过后，在 `KeymoteRuntime.engineQueue` 上顺序执行：
1. 若当前打开了交互工具或总览，先安全关闭（确保不会留着旧配置的虚拟键盘/网格指针挂在屏幕上）；
2. 清理待决手势/定时器/持续态，执行 `executor.emergencyReleaseAll()` 与 `voiceCoordinator.emergencyCleanup()` 防卡键；
3. 原子替换引擎 `KeymoteProfile`，同步刷新 `GridPointerController`、`VirtualKeyboardController` 与 `VoiceSessionCoordinator`（仅静默更新时序参数，不动当前麦源）；
4. 触发底部 HUD 轻提示 `配置已重载`（如含非阻塞 Warning 则附短提示）。

### 5.3 `runCommand` 安全边界与非阻塞执行
- 新增持久化安全开关 `UserDefaults["keymote.security.allowExternalCommands.v1"]`（**默认 `false`**）。
- 配置文件包含 `runCommand`（包括嵌在 `macro.steps` 中的命令）时：
  - 配置照常加载，不影响其余按键；
  - 若开关为 `false`，在菜单栏显式展示「允许执行外部命令」切换行及涉及的命令路径；实际触发该按键时拦截执行并弹 HUD 提示 `已拦截外部命令 · 请在菜单栏启用`；
  - 若开关为 `true`，直接放行。
- 同步改造 `ActionExecutor.runCommandAsync`：不再在单条串行 `commandQueue` 内调用 `proc.waitUntilExit()`，改为独立并发拉起并通过 `terminationHandler` 回收，防止某个慢速/常驻 CLI 命令阻塞后续命令执行。

---

## 6. 菜单栏与总览 UI 适配

1. **菜单栏层切换区（[StatusBarController.swift](../Sources/KeymoteApp/StatusBarController.swift)）**：
   - 当全部可切换层 `<= 3` 且无按需层时，保持现有单行横向分段条（零变化）；
   - 当层数 `> 3` 或存在按需层时，自动切换为与「语音麦源」一致的紧凑下拉选择器（上半部分为主循环层，分隔线下方列出按需层并标注 `应用` / `前缀`）。
2. **菜单栏配置管理区**：
   - 紧凑状态行：显示 `内置默认` / `config.jsonc` / `配置错误（保留旧版）`（含可悬停/查看的具体错误路径）；
   - 操作按钮：`打开配置`（首次自动生成模板 + Schema）、`重载`、`复制完整生效配置`（替代原先写死导出 `DefaultKeymap.make()` 的 [AppViewModel.swift](../Sources/KeymoteApp/AppViewModel.swift)，改为导出当前实际生效配置）；
   - 当配置含 `runCommand` 时动态出现「外部命令」安全开关行；
   - 在配置子菜单中提供「复制当前前台 App Bundle ID」（方便编写 `appRules`）。
3. **全屏总览顶栏（[OverviewOverlayView.swift](../Sources/KeymoteApp/OverviewOverlayView.swift)）**：
   - 按 `主循环层 | 按需层（带弱标签） | 工具` 三段分组排列，支持多层自动紧凑缩放，避免 5–8 个层撑爆顶部栏。
4. **临时前缀层提示**：沿用现有全屏 `OverviewOverlayView`，本阶段不新增独立底部浮卡。

---

## 7. 完整示例配置

### 示例 1：首次「打开配置」自动生成的精简模板（`~/.config/keymote/config.jsonc`）

```jsonc
{
  "$schema": "./keymote.schema.json",
  "schemaVersion": 1,
  // 默认继承内置 3 层预设（窗口 window / 标签 tab / 影音 media + 网格指针 + 虚拟键盘），仅需填写差异项；
  // 如需从零完全自定义，改为 "none"。
  "extends": "builtin:default",

  // 示例 1：微调全局鼠标光标或滚轮速度（取消注释即可生效）
  // "motion": {
  //   "pointer": { "maxSpeedPtPerSec": 1400 },
  //   "scroll": { "invertDirection": false }
  // },

  // 示例 2：通过共享模板统一自定义语音输入法快捷键（支持单次组合键或 *2 连按，如 fn*2）
  // "templates": {
  //   "myVoice": {
  //     "voice": {
  //       "tap": "voiceToggle:lopt+space",
  //       "doubleTap": "os:cycleVoiceMicSource",
  //       "hold": "voicePTT:ropt+space",
  //       "holdMs": 220,
  //       "doubleTapWindowMs": 200,
  //       "label": "语音"
  //     }
  //   }
  // },
  // "layers": {
  //   "window": { "useTemplates": ["myVoice"] },
  //   "tab": { "useTemplates": ["myVoice"] },
  //   "media": { "useTemplates": ["myVoice"] }
  // },

  // 示例 3：内置已默认在主流浏览器切入 tab 层、主流影音应用切入 media 层；
  // 可用 "appRulesMode": "prepend" 追加个人应用规则（或设 "appRules": [] 关闭默认自动切层）
  // "appRulesMode": "prepend",
  // "appRules": [
  //   {
  //     "bundleIDs": ["com.mitchellh.ghostty", "com.microsoft.VSCode"],
  //     "layer": "tab"
  //   }
  // ]
}
```

### 示例 2：进阶多场景配置（共享模板 + 自定义 `filmwm` 主循环层 + 按需 App 自动层 + 工具参数）

```jsonc
{
  "$schema": "./keymote.schema.json",
  "schemaVersion": 1,
  "extends": "builtin:default",

  // 仅以下 4 层参与 Power 单击循环；下方的 "notes" 层未列入，仅由 appRules 自动激活
  "layerOrder": ["window", "tab", "media", "filmwm"],

  "timing": {
    "holdMs": 230,
    "overlayIdleTimeoutMs": 30000
  },

  "motion": {
    "pointer": {
      "maxSpeedPtPerSec": 1350,
      "rampDurationSec": 0.45
    }
  },

  // 声明式跨层共享键模板（加载期静态展开，各层运行时仍保持完全独立）
  "templates": {
    "personalVoice": {
      "voice": {
        "tap": "voiceToggle:lctrl+lshift+lcmd",
        "doubleTap": "os:cycleVoiceMicSource",
        "hold": "voicePTT:rctrl+rshift+rcmd",
        "holdMs": 220,
        "doubleTapWindowMs": 200,
        "label": "语音"
      }
    },
    "globalAnchors": {
      "power": {
        "tap": "cycleLayer:next",
        "hold": "overview",
        "holdMs": 260,
        "label": "切层"
      },
      "tv": {
        "tap": "tool:virtualKeyboard",
        "label": "虚拟键盘"
      }
    }
  },

  "layers": {
    // 1. 对内置 window / tab / media 层叠加个人语音模板（其余键自动继承）
    "window": {
      "useTemplates": ["personalVoice"],
      "bindings": {
        "back": {
          "tap": "key:lctrl+lopt+n",
          "doubleTap": "key:lctrl+lopt+b",
          "hold": "key:lcmd+q",
          "holdMs": 420,
          "label": "导航/退应用"
        }
      }
    },
    "tab": { "useTemplates": ["personalVoice"] },
    "media": { "useTemplates": ["personalVoice"] },

    // 2. 新增第 4 个主循环层：外部平铺窗口流控制（需在菜单栏开启「允许执行外部命令」）
    "filmwm": {
      "name": "平铺窗",
      "useTemplates": ["globalAnchors", "personalVoice"],
      "bindings": {
        "left":  { "tap": { "type": "runCommand", "executable": "/usr/local/bin/filmwmctl", "arguments": ["focus", "left"],  "label": "左窗" } },
        "right": { "tap": { "type": "runCommand", "executable": "/usr/local/bin/filmwmctl", "arguments": ["focus", "right"], "label": "右窗" } },
        "up":    { "tap": { "type": "runCommand", "executable": "/usr/local/bin/filmwmctl", "arguments": ["focus", "up"],    "label": "上窗" } },
        "down":  { "tap": { "type": "runCommand", "executable": "/usr/local/bin/filmwmctl", "arguments": ["focus", "down"],  "label": "下窗" } },
        "ok":    { "tap": "os:missionControl", "hold": "tool:gridPointer", "holdMs": 240, "label": "调度/网格" },
        "back":  { "tap": "key:primary+w", "label": "关窗" },
        "home":  { "tap": "os:showDesktop", "hold": "os:appExpose", "holdMs": 260, "label": "桌面/窗览" },
        "volUp":   { "hold": { "mode": "repeat", "action": "media:volumeUp",   "fireOnDown": true, "intervalMs": 80 } },
        "volDown": { "hold": { "mode": "repeat", "action": "media:volumeDown", "fireOnDown": true, "intervalMs": 80 } }
      }
    },

    // 3. 按需 App 自动层（未写入 layerOrder，不打扰 Power 切层循环）
    "notes": {
      "name": "笔记",
      "useTemplates": ["globalAnchors", "personalVoice"],
      "bindings": {
        "up":      { "tap": "key:up",    "hold": "smoothScroll:up",   "holdMs": 160, "label": "上/上滚" },
        "down":    { "tap": "key:down",  "hold": "smoothScroll:down", "holdMs": 160, "label": "下/下滚" },
        "left":    { "tap": "key:primary+[", "label": "后退" },
        "right":   { "tap": "key:primary+]", "label": "前进" },
        "ok":      { "tap": "mouse:left", "doubleTap": "key:return", "hold": "tool:gridPointer", "holdMs": 240 },
        "back":    { "tap": "key:esc", "hold": "resetLayer", "holdMs": 260, "label": "退出/回默认" },
        "home":    {
          "tap": {
            "type": "macro",
            "label": "新建笔记",
            "defaultDelayMs": 20,
            "steps": ["key:primary+n"]
          },
          "hold": "os:missionControl",
          "holdMs": 280
        },
        "volUp":   { "tap": "key:pageUp",   "doubleTap": "key:home", "hold": "smoothScroll:up",   "holdMs": 180 },
        "volDown": { "tap": "key:pageDown", "doubleTap": "key:end",  "hold": "smoothScroll:down", "holdMs": 180 }
      }
    }
  },

  // 在内置浏览器(tab)与影音(media)规则之前叠加个人应用规则
  "appRulesMode": "prepend",
  "appRules": [
    {
      "bundleIDs": ["com.apple.Notes"],
      "layer": "notes"
    }
  ],

  "voice": {
    "fallbackToSystemWhenUnavailable": true,
    "commitGraceMs": 250,
    "drainTimeoutMs": 350,
    "preRollMaxMs": 1500
  },

  "tools": {
    "gridPointer": {
      "previewGroups": [3, 2, 1],
      "actionCycle": ["left", "right", "doubleLeft", "moveOnly", "drag"],
      "showDiagonals": true
    },
    "virtualKeyboard": {
      "initialDockPosition": "bottom"
    }
  }
}
```

---

## 8. 落地与验收状态（`v0.15.0` 全量完成）

1. **阶段 1（`KeymoteCore` 全量配置内核、增量差分编码、分类图标库、国际化引擎与单测 · ✅ 已落地）**：
   - `Localization/L10n.swift` + `Resources/Localization/{en,zh-Hans}.json`（零依赖集中词典、`system / zh-Hans / en` 严格英文兜底、语言无关规范内置模型与动态展示本地化）；
   - `KeymoteIconCatalog`（集中四级图标规范 + 6 分类 × 12 枚 SF Symbol 精选库 + `Layer.icon` 与四大工具 `name`/`icon` 自定义与默认值归一化）；
   - `CodingKeyRepresentable`、`Keymap.cycleLayerIDs` / `allOrderedLayerIDs`、`KeymoteProfile`（含 `HUDConfig.pillPosition` 5 方位与四大工具全量配置）、`KeymoteEngine.reloadProfile` / `refreshLocalization` / 总览 `菜单` 键 `.openSettings(OverviewTarget)` 深链，以及零模式一次性应用进入自动切层（内置主流浏览器 → `tab`、主流影音应用含 Apple Music → `media`，未命中维持原选中层）；
   - `JSONCPreprocessor`（带行列映射与注释探测的零依赖注释/尾逗号剥离）、`KeyChordDSL`、`ProfileCodec`（全量覆盖 3 层默认预设 `window/tab/media`、层 `icon`、`hud.pillPosition`、`voiceToggle:*N`、`resetLayer`、`appRules` 及删除内置层时自动裁剪继承规则、`timing`、`motion`、`voice`、`tools.{gridPointer,virtualKeyboard,toolPalette,appSwitcher}` 全量参数与外观覆写、双语起始模板与 100% 无损导出）、`ProfilePatchEncoder`（最小增量 Diff 写回与 `ConfigSourceMetadata` 手写注释/模板探测）、`ProfileEditingHelpers`（全局 `motion` 迁移、层删/改名级联清理、1KRO 延迟诊断）、`ProfileValidator`、`ProfileJSONSchema`；
   - `KeymoteCoreTests` 共 79 项核心单测（11 个 Suite）全绿。
2. **阶段 2（`KeymoteMac` 热重载与安全写回 + `KeymoteApp` 原生 GUI 设置窗口、实时多语言与 CLI 闭环 · ✅ 已落地）**：
   - `ConfigStore` + `ConfigFileWatcher`（父目录监听 + 200ms 防抖 + SHA256 去重 + 首次模板与 Schema 生成 + `ConfigStore.save` 原子最小 Diff 写盘、首次覆盖自动 `.bak` 备份与 `updateKnownSignature` 杜绝自重载回环）；
   - `KeymoteRuntime` 原子重载闭环（关工具/防卡键/更新引擎与四大工具配置/保留 `UserDefaults` 麦源/Last-Known-Good 回滚/忽略自身菜单栏与设置窗激活）+ 物理键安全拾取拦截钩子 `setKeyCaptureHandler` + 总览 `菜单` 键直达设置回调 `setOpenSettingsHandler` + `KeyChordRecorderCodec`（全量双向 `CGKeyCode` 与左右修饰位解码 + 纯修饰键峰值聚合 `ModifierPeakTracker`）；
   - `ActionExecutor` 外部命令默认关闭总开关拦截 + 非阻塞并发子进程回收 + 离散动作胶囊反馈白名单；
   - **原生 CrAnE GUI 设置窗口**（三组可展开树状侧栏共 7 入口：可展开「按键与层」与「工具」直达四大工具全量可视化编辑器、应用规则、手感与时序、语音、通用与外观、配置与安全；支持 6 分类图标与自定义名称、总览 `菜单` 键深链定位、`系统默认 / 简体中文 / English` 实时热切换与 `{en,zh-Hans}.lproj/InfoPlist.strings` 系统权限弹窗本地化、280ms 防抖自动保存 + 50 步 `⌘Z/⇧⌘Z` 撤销重做、开窗显示于 Dock 与 `⌘Tab`、`⌘W` 仅关窗回落菜单栏后台、`⌘Q` 退出、自定义令牌悬浮滚动条 `KMScrollView`）；
   - `StatusBarController`、`OverviewOverlayView`、`HUDWindowController`、`GridPointerController`、`VirtualKeyboardController`、`ToolPaletteController`、`AppSwitcherController` 与 `--validate-config [path] [--json]` / `--print-schema` CLI；
   - `KeymoteMacTests` 共 23 项 macOS 单测全绿（合计 **102 项**），当前版本 `v0.15.0 (build 27)` 已通过 `./scripts/build-app.sh --install --launch` 全链路验收。
