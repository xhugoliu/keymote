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

## 下一步讨论 / 实验入口

1. （可选）剩余 3 项非阻塞小验证：`2BED` 充电字节（后续写 BLE 语音模块时顺带测）、红外避坑、NFC 彩蛋。
2. 细化 **1KRO 单手交互模型** 与 **遥控器版 Clickey 指针拓扑**（`3×2` 物理网格 / `6×6` combo / 纯拇指轴向二分），以及原生移植 vs 给 `Clickey` 加 IPC 的工程取舍。
