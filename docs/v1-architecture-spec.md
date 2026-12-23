# Keymote v1 架构与数据结构规范

> 状态：**已拍板（2026-12-23）**，作为 Phase 1 SwiftPM 落地的唯一设计基线。  
> 硬件真值边界遵循 [hardware-dossier.md](hardware-dossier.md) 与 [2026-12-21-hid-matrix-report.md](experiments/2026-12-21-hid-matrix-report.md)（严格 `1KRO`、`VID=0x2717 / PID=0x32B8`、`hidutil` 屏蔽与退出恢复）。

---

## 1. 模块边界（SwiftPM 强制编译期解耦）

| Target | 依赖 | 职责 |
| --- | --- | --- |
| `KeymoteCore` | 仅 `Foundation`（**禁止 `AppKit`/`IOKit`/`CoreGraphics`**） | 纯值类型配置模型（`Codable & Sendable`）、RC003 原始报文解析与边沿差分、虚拟时钟驱动的纯状态机 `KeymoteEngine`、内置网格指针引擎 `GridPointerEngine`、v1 硬编码默认键位实例 `DefaultKeymap` |
| `KeymoteMac` | `KeymoteCore` + `IOKit` + `CoreGraphics` + `AppKit` | 权限检查、`NativeKeyShield`（`hidutil`）、`RC003HIDSource`（`device+manager` 双路回调去重）、前台应用监听、`CGEvent` 键鼠合成（支持左右纯修饰键、定点双击、多帧拖拽）、120 Hz 平滑指针与带 `CGScrollPhase` 的平滑滚轮驱动、`ToolRouter` 协议、运行时总控 `KeymoteRuntime` |
| `KeymoteApp` | `KeymoteCore` + `KeymoteMac` + `SwiftUI` + `AppKit` | 菜单栏控制中心（连接/权限/当前层/JSON 导出/复位/退出自动恢复屏蔽）、底部轻角标 + Clickey 风格全屏遮罩键位卡（SayAll 展开式 13 键三手势 + 贝塞尔引线）、内置全屏网格指针工具 `GridPointerController` |
| `KeymoteCoreTests` | `KeymoteCore` + `Testing`（Swift Testing） | 25 项确定性单测（4 个 Suite）：虚拟时钟状态机、网格指针 `3+2+1` 裁剪与拖拽、`Codable` 往返、HID 报文解析与边沿追踪（纯 CLT 兼容，不依赖完整 Xcode `XCTest`） |

**核心迭代原则**：v1 只在 `DefaultKeymap.swift` 里写死**配置数据实例**，引擎和驱动绝不硬编码任何具体按键规则。后续接入 JSON/TOML 热重载、配置 GUI、虚拟键盘/工具盘或新遥控器硬件时，`KeymoteCore` 零重写。

---

## 2. 术语与核心模型

- **物理按键 (`KeyID`)**：开放字符串包装类型（`RawRepresentable, Codable, Hashable, Sendable`），提供 RC003 13 键静态常量（`.power`, `.voice`, `.up`, `.down`, `.left`, `.right`, `.ok`, `.back`, `.home`, `.menu`, `.volUp`, `.volDown`, `.tv`），与底层 HID Usage 彻底解耦。
- **层 (`Layer`)**：**各层完全独立，不做跨层继承或按键穿透**。每层持有一张 `bindings: [KeyID: KeyBehavior]`，未出现的键与未填写的手势默认均为空（无动作）。
- **键行为 (`KeyBehavior`)**：描述单颗键在某一层下的 3 种手势绑定：
  - `tap: Action?` — 单击
  - `doubleTap: Action?` — 双击
  - `hold: HoldAction?` — 按住行为（三选一互斥）：
    - `.trigger(Action)` — 达长按阈值触发一次
    - `.repeat(Action, fireOnDown:delayMs:intervalMs:)` — 按住周期连发，松手即停
    - `.continuous(ContinuousAction)` — 按下开始、松手或断连必结束的持续态（如 PTT 按住说话、平滑移动光标、平滑滚轮、长按预览键位卡）
- **交互工具 (`ToolID` / `Action.openTool`)**：区别于静态层与普通动作的内置交互微应用（如 `ToolID.gridPointer` 网格指针，后续扩展虚拟键盘、工具盘）。打开后临时接管全部物理按键并展示专属界面，完成或取消后归还控制权。
- **键位组合 (`KeyChord`)**：由 `modifiers: [ModifierKey]`（严格区分左右修饰键 `leftControl/rightControl/...`）与可选 `key: KeyboardKey?` 组成；当 `key == nil` 时表示**纯修饰键组合**（原生支持微信输入法 `左⌃左⇧左⌘` 与 `右⌃右⇧右⌘`）。

---

## 3. 层选择优先级（单层生效）

任意时刻只有 **1 个当前生效层**，按以下优先级直接选中（无键级合并/穿透）：

1. **交互工具 (`Tool`)**（如内置网格指针，未来虚拟键盘/工具盘；开启时临时接管原始按键边沿事件）
2. **临时层栈 (`Transient`)**（统一 `&osl` 一次性层与 Leader 多步命令树；犹豫超过 `whichKeyDelayMs` 弹出 13 键卡，触发叶子动作或按未绑定键/超时后自动清栈）
3. **锁定层 (`Locked Layer`)**（`&to` / `&tog` 手动切入，优先级高于 App 自动层，不被切换窗口打断）
4. **App 自动层 (`App-Aware`)**（根据前台应用 `bundleID` 自动匹配）
5. **底座层 (`Base`)**

---

## 4. 按需延迟消歧与防卡键

在 `keyDown` 时锁定当前层解析到的 `KeyBehavior`，按已填手势自动选择最低延迟路径：

1. 仅配 `tap` → `keyDown` 0ms 立即触发。
2. 仅配 `hold = .continuous` 或 `.repeat(fireOnDown: true)` → `keyDown` 0ms 立即开始持续态/首拍。
3. 配 `tap` + `hold`（无 `doubleTap`）→ 提前 `keyUp` 立刻触发 `tap`，达 `holdMs` 立刻切入 `hold`。
4. 配 `doubleTap` → 首次短按 `keyUp` 后开启 `doubleTapWindowMs` 窗口；窗口内再按同键在第二次 `keyDown` 立即触发 `doubleTap`；窗口内按其他键时立即冲刷提交挂起的 `tap` 再响应新键。
5. **防卡键闭环**：蓝牙断连、系统休眠、应用退出或 `.resetAll` 时，引擎自动发射 `.endContinuous`，驱动层同步释放所有按住的修饰键与运动定时器。

---

## 5. v1 首批硬编码 3 层绑定（`默认 → 层 2 → 层 3`）

- 3 个独立层通过 `Keymap.layerOrder` 排序，共同绑定 `Power` 键：
  - **单击**：`cycleLayer(step: 1)` 正向循环切层（`默认 → 层 2 → 层 3 → 默认`）
  - **双击**：`cycleLayer(step: -1)` 逆向循环切层
  - **长按（≥ 260ms）**：`Action.toggleWhichKeyCard` 开关当前层 13 键键位卡（toggle 常驻，开启后可直接单击/双击电源在键位卡界面切层，再次长按关闭）
- `层 2`、`层 3` 其余 12 键留空待按场景填充；`Base`（`默认`）层绑定如下：

| 物理键 | 手势 | 动作 |
| --- | --- | --- |
| `Power` | `tap` / `doubleTap` / `hold (.trigger)` | 单击下一层 / 双击上一层 / 长按开关（toggle）13 键键位卡（可在键位卡界面直接切层） |
| `↑ / ↓ / ← / →` | `tap` / `hold (.continuous)` | 单击：方向键（`↑ / ↓ / ← / →`）；按住（≥ 180ms）：120 Hz 平滑变速移动鼠标光标（加速至 `1200 pt/s`） |
| `OK` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：鼠标左键；双击：回车（`Return`）；长按（≥ 240ms）：打开内置 **网格指针工具 (`ToolID.gridPointer`)**（6 层四叉树 `1/4096`，`3+2+1` 组合预览矢量箭头，`OK` 短按点击 / **长按对称退出**，`返回` 撤销，`主页`/`音±` 切 5 态点击动作含拖拽，`菜单` 切屏） |
| `Back` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：`Ctrl+Tab`；双击：`Ctrl+Shift+Tab`；长按（≥ 320ms）：`Cmd+W` |
| `Home` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：`Ctrl+Option+N`；双击：`Ctrl+Option+B`；长按（≥ 280ms）：调度中心（`Mission Control`） |
| `Menu` | `tap` / `doubleTap` / `hold (.trigger)` | 单击：下一曲（`NX_KEYTYPE_FAST`）；双击：上一曲（`NX_KEYTYPE_REWIND`）；长按（≥ 260ms）：播放/暂停（`NX_KEYTYPE_PLAY`） |
| `Vol+` | `tap` / `doubleTap` / `hold (.continuous)` | 单击：`Page Up`；双击：`Home`；按住（≥ 200ms）：120 Hz 平滑上滚（带 `CGScrollPhase` 避免 Mos 劫持，对齐 `p31n` 曲线） |
| `Vol-` | `tap` / `doubleTap` / `hold (.continuous)` | 单击：`Page Down`；双击：`End`；按住（≥ 200ms）：120 Hz 平滑下滚 |
| `Voice` | `tap` / `hold (.continuous)` | 短按：`左⌃左⇧左⌘`（微信输入法开关语音）；长按：`右⌃右⇧右⌘`（微信输入法按住说话，松手结束） |
| 其余键 (`TV`) | 空 | 留空，随时在 `DefaultKeymap.swift` 追加 |

---

## 6. 内置网格指针工具 (`ToolID.gridPointer`) 与构建安装

- **裁剪拓扑**：默认 6 层 `2×2` 四叉树（`1/4096` ≈ `23×15 px`），通过 `GridPointerConfig.previewGroups = [3, 2, 1]` 分三组预览：
  1. 第 1～3 层：`8×8`（三箭头如 `←↑↓`）→ `4×4`（两箭头如 `↑↓`）→ `2×2`（单箭头）
  2. 第 4～5 层：`4×4`（两箭头如 `→←`）→ `2×2`（单箭头）
  3. 第 6 层：`2×2`（单箭头），末拍自动执行动作
- **视觉与接管键位**：与全屏键位卡共用 `OverlayTheme`（Clickey `#000000` 暗遮罩 + 层次线 + 矢量方向箭头 + 中心准星点 + 拖拽虚线预览）；进入/退出对称绑定为 **`OK` 长按（≥ 240ms）**，工具内 `↑↓←→` 0ms 裁剪、`OK` 短按点击、`返回` 撤销、`主页/音±` 切换 5 态点击动作（左/右/双击/仅移动/拖拽）、`菜单` 切外接显示器。
- **持久化签名与安装**：运行 `./scripts/setup-codesign.sh` 生成本机 10 年期自签证书 `Keymote Local Dev`，随后用 `./scripts/build-app.sh --install --launch` 自动跑单测、release 编译、固定 Designated Requirement 签名并覆盖安装到 `/Applications/Keymote.app`，跨版本重编不掉 TCC 权限。
