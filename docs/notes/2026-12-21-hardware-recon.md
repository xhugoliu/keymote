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

## 下一步讨论 / 实验入口

1. 先写一个极简 Swift `IOHIDManager` 探针，把手里这只 `RC003` 的 **13 键并发/鬼影矩阵** 实测出来（决定键位引擎能不能放开做 Combo 并击）。
2. 顺手核验 Type-C USB 枚举、`2BED` 充电字节、红外发波与 NFC 标签可写性。
3. 细化「遥控器版 Clickey 指针交互」采用 **`3×2` 物理映射 / `6×6` combo / 拇指轴向二分** 中的哪一种，以及原生移植 vs 给 Clickey 加 IPC 的取舍。
