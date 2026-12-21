# 2026-12-21 硬件摸底、方向收敛与项目立项 (`Keymote`)

## 背景

手头有一只 **小米蓝牙遥控器 2 Pro (`RC003`)**，试用 [HD838A/remote-mic-app](https://github.com/HD838A/remote-mic-app)（SayAll）后觉得只把它当成“语音麦 + 12 个扁平快捷键”远未发挥硬件潜力。结合长期 QMK/ZMK 经验，先对硬件和协议彻底摸底，再决定后续玩法。

## 本轮已确认的关键事实

1. **不拆机锁死硬件底子**：通过 macOS `system_profiler` 和 `ioreg` 直接读到 `RC003` 的指纹（`C0:5D:39` 江苏汇通 ODM、`VID 0x2717 / PID 0x32B8`、`MIOM`、`V2.0`、`FW 2671`、`ReportInterval=8000` µs），结合 GATT `0x01BF`（OnMicro SIG Company ID）、`0xFE59`（OnMicro DFU）与姊妹机 `RC001-MS` 拆解，确定主控属于 **昂瑞微 OnMicro `OM6623` / `OM662x`（Cortex-M4 @ 64 MHz）** 家族。
2. **明确硬件边界**：有 13 键、麦克风（ATVV 16 kHz ADPCM）、300 mAh 锂电 + `2BED` 充电状态、顶部红外管、无源 NFC 贴纸；**无陀螺仪、无背光、无蜂鸣器**。
3. **HID 关键发现**：Report ID `0x01` 协议层定义了 **3 × 16-bit 并发槽位（3KRO）**，且 macOS `IOHIDManager` 原生可见 `Back (0xF1)`、`Vol+ (0x80)`、`Vol- (0x81)`，不受 Windows `kbdhid` 限制；另存在 3 个 120 字节的 Vendor Report（ID `6`/`7`/`8`）待观察。

## 本轮敲定的方向

- **立项并开源**：定名 **`keymote`**（`key` + `remote`），记录硬件调研与有价值的讨论，后续直接基于本仓库开发。
- **收敛范围**：
  - 路线 B（硬件中间人 Dongle）和路线 C（拆机给 OM6623 刷自制固件，且无现成 Zephyr/ZMK 移植）**暂不考虑**；
  - 聚焦 **路线 A（零拆机宿主端引擎）**，**前期仅适配 macOS**。
- **补齐鼠标指针短板**：遥控器作为真正的电脑输入设备，指针移动是刚需；引入自有项目 [xhugoliu/clickey](https://github.com/xhugoliu/clickey) 的分层区域裁剪思路来破局（详见 [架构路线与交互构想](../architecture-and-ideas.md#33-指针控制与-clickey-结合的深度分析)）。

## 实机测试补充：1KRO 一锤定音（同日下午）

使用自研的 `Keymote HID Probe.app` 完成真机探测（完整脱敏数据见 [2026-12-21-hid-matrix-report.md](../experiments/2026-12-21-hid-matrix-report.md)）：

- **13 颗单键全部通过 Down/Up 边沿验证**（macOS `IOHIDDevice` 回调 + `hidutil` 原生键屏蔽在 macOS 27.3 上工作稳定，共捕获 132 帧，无未知 Usage，Report ID `6/7/8` 为 0 次）。
- **22 组代表性双键全部无法同帧并发（Max Rollover = `1KRO`）**：尽管 HID 描述符声明了 3 个 16-bit 槽位，原厂 `FW 2671` 仅支持单键上报（三键与鬼影测试随即取消）。
- **对架构的正向意义**：尽早排除了物理 `&combo` 与按住切层 `&mo`/`&lt`，交互模型直接收敛为更贴合单拇指手感的 **模态锁层 (`&to`) + 一次性层 (`&osl`) / Leader 时序前缀 + 单键多态 + App-Aware 自动切层 + 纯 1KRO Clickey 指针控制**。

- **Type-C 纯充电口实证**：使用可传数据的 Type-C 线连接 Mac（充电灯亮），完整 `ioreg -p IOUSB` 与 `/dev/cu.*` 均无任何 USB/串口/有线 HID 枚举，彻底排除有线模式。

## 场景与核心方向拍板（同日下午）

1. **核心使用画像**：窗口间切换、浏览文章（平滑滚动 + 少量点击）、浏览对话，且明确包含 **天冷时把遥控器揣在口袋里盲操** 的高频场景。
2. **宿主端核心优势**：与盲操作的硬件 QMK/ZMK 不同，`Keymote` 可在屏幕上**实时展示层信息与键位提示（`which-key` 风格无焦点 HUD）**并**随时唤出微工具**，大幅降低多层的记忆负担；配合 **App-Aware 自动切层**，让默认层随前台应用无缝切换。
3. **文字与快捷键输入分工**：
   - 语音仍是主要文字输入，但交由**第三方语音输入法**处理，`Keymote` 优先做好物理按键唤醒（揣口袋配合耳机/眼镜/电脑麦零驱动即用；ATVV 无线麦列为后续可选）；
   - 必要时一键唤出**屏幕虚拟键盘（D-Pad 选字符）**，修饰键（`⌘/⌃/⌥/⇧`）采用**粘滞/锁定/释放**模式解决 1KRO 组合快捷键输入。
4. **网格指针决策**：**不联动外部 `Clickey.app`**，改为在 `Keymote` 内置一套纯 Swift 网格指针工具；因对该方案高度自信，**优先级置后**，优先打磨键位引擎、HUD、窗口切换、平滑滚动与虚拟键盘。

## 跨项目脑暴归档（同日下午）

翻阅并串联了已有个人项目生态（尤其是 [touckey](https://github.com/xhugoliu/touckey) 的 `LabInteraction`、`BehaviorReducer` 与 `ModifierMode`，以及 `filmwm` / `clickey` / `p31n` / `keypulse`），将双 5×5 中心归位虚拟键盘、Preset/Locked 修饰键、状态差分防卡键、对称层轨、时间槽长按 HUD、变速像素滚屏、口袋防误触锁、AX 语义跳转等 15 条灵感统一归档至 [docs/brainstorm-ideas.md](../brainstorm-ideas.md)，暂不急于定死最终范围，留待后续随时翻阅与收敛。

## 下一步讨论 / 实验入口

1. 设计 **第一版 13 键“揣口袋盲操”默认键位与层草图**（包括 App-Aware 默认层、窗口切换、`&osl`/Leader 布局、一键安全复位键，以及 D-Pad 虚拟键盘交互细节）。
2. 敲定配置文件格式（如 TOML，延续 `filmwm` 风格）与 Phase 1 MVP 工程骨架。
