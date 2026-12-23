# 2026-12-23 Phase 1 v1 工程落地、滚轮实测排障与内置网格指针工具

## 1. 数据模型与架构收敛

- **SwiftPM 三层编译期隔离**：采用 `Package.swift`（Swift 6 / macOS 14+）拆分为纯逻辑库 `KeymoteCore`（零 `AppKit`/`IOKit`/`CoreGraphics` 依赖）、macOS 系统驱动层 `KeymoteMac`、菜单栏与全屏遮罩层 `KeymoteApp`，配合仅需 Command Line Tools 即可运行的 **Swift Testing** 单测套件（`--enable-swift-testing --disable-xctest`，无需安装完整 Xcode）。
- **“写死配置实例，不写死引擎逻辑”**：所有键位模型（`KeyID` / `LayerID` / `ToolID` / `KeyBehavior` / `Action` / `ContinuousAction` / `Keymap`）做成 `Codable & Sendable` 纯值类型，v1 先在 `DefaultKeymap.swift` 中用 Swift 直接构造以高速迭代，后续无缝切换 JSON/TOML 热重载。
- **各层完全独立 + 极简术语体系**：
  - 放弃跨层继承与单槽补丁，运行时只按单一优先级选中 **1 个生效层**（`Tool > Transient > Locked > App-Aware > Base`），未绑定的键与手势默认空（无动作）；
  - 定名三元概念：**层 (`Layer`)**、**动作 (`Action` / `HoldAction`)**、**交互工具 (`Tool`)**（打开后临时接管全部物理按键并展示专属界面，完成或取消后归还控制权）。

## 2. 真机试跑中的关键技术突破

1. **微信输入法左右纯修饰键热键 (`KeyChord`)**：
   - 微信输入法「启动语音输入」为 `左⌃左⇧左⌘`、「按住说话」为 `右⌃右⇧右⌘`，均是不含普通键的**纯修饰键组合**且区分左右；
   - `KeyChord` 将主键设为可选（`key: KeyboardKey?`），并显式区分左右 `ModifierKey`，在 `CGEventKeySynthesizer` 中按 `CGEventType.flagsChanged` + 具体左右虚拟键码 + `IOLLEvent.h` `NX_DEVICE*` 掩码顺序合成，让单颗 `Voice` 键同时支持短按开关与长按说话（断连/休眠必释放防卡键）。
2. **120 Hz 平滑滚轮被 `Mos.app` 劫持放大的根因定位与修复**：
   - 初期实测滚轮速度异常过快且下调参数无效；搭建临时 `ScrollInspector` 测速标尺窗口抓帧后确认两点根因：
     1. CoreGraphics `CGEvent(scrollWheelEvent2Source:units:.pixel)` 对 `1–2 px` 微小帧也会把整数行字段 `deltaAxis1` 夹成 `1`；
     2. 帧内 `scrollPhase == 0 && momentumPhase == 0` 导致本机运行的 `Mos.app` 将 120 Hz 连续像素帧全部误判为物理鼠标滚轮刻度并放大到 `~14,500 px/s`。
   - **最终方案**：按 macOS 真实触控板规范发送 `CGScrollPhase`（`began` / `changed` / `ended`）+ 累计每 10 px 才进 1 个整数行 + 投递到 `.cgSessionEventTap`，并对照同一测速窗口录得的 `p31n` 键盘实测曲线对齐到 `320 → 1100 px/s`，实现 Mos 1:1 透传与松手即停。
3. **本机固定自签证书解决重编掉 TCC 权限**：
   - 新增 [scripts/setup-codesign.sh](../../scripts/setup-codesign.sh) 在登录钥匙串生成本地 10 年期代码签名证书 `Keymote Local Dev`，配合 [scripts/build-app.sh](../../scripts/build-app.sh) `--install --launch` 以固定 Designated Requirement 覆盖安装至 `/Applications/Keymote.app`，重编不再反复丢失「输入监控 / 辅助功能」授权。

## 3. 全屏键位遮罩与内置网格指针工具落地

- **Clickey 统一视觉全屏键位卡**：放弃迷你浮窗，统一采用 Clickey 的全屏半透明暗遮罩（`OverlayTheme`）+ 居中金属质感 `RC003` + SayAll 展开式左右 13 张三手势卡片 + 无交叉贝塞尔引线；绑定在 **电源键长按预览、松手即隐**（单击正向切层、双击逆向切层，预置 `默认 / 层 2 / 层 3`）。
- **内置纯 Swift 网格指针工具 (`ToolID.gridPointer`)**：
  - 复用 `clickey` 纯函数 `Region` 裁剪思路，面向 RC003 单拇指特点采用 **`OK` 长按（≥ 240ms）对称进/退**；
  - 6 层 `2×2` 四叉树（`1/4096` ≈ `23×15 px`），采用 **`3 + 2 + 1` 分组组合预览**（`8×8` 三箭头 → `4×4` 两箭头 → `2×2` | `4×4` 两箭头 → `2×2` | `2×2`），以自绘矢量粗箭头（`↑ → ← ↓`）替代字母，三眼即可精准落点；
  - 支持 `OK` 短按随时点击、`返回` 逐拍撤销、`主页/音±` 切换 5 态点击动作（左/右/双击/仅移动/两段式平滑拖拽）、`菜单` 多屏切换。
- **网页浏览键位闭环**：默认层补齐十字盘单击方向键 / 长按平滑指针、`Vol±` 单击 `PgUp/PgDn` / 双击 `Home/End` / 长按平滑滚轮、`返回` 切标签与 `Cmd+W`、`主页` `Ctrl+Opt+N/B` 与长按原生调度中心（`/System/Applications/Mission Control.app`）。
