# Keymote

把 **小米蓝牙遥控器 2 Pro (`RC003`)** 改造成面向 macOS 的键盘级单手无线输入设备：结合 **QMK/ZMK 风格的层 / 并击 / Hold-Tap 状态机**、**ATVV 原始语音流**，以及 **类 Clickey 分层网格指针控制**。

> 当前阶段：**硬件探底与架构设计沉淀（尚未开始正式代码实现）**。

## 当前范围与约束

- **技术路线**：采用 **路线 A（零拆机 / 零刷机，macOS 原生宿主端引擎）**，前期仅适配 macOS。
- **暂不考虑**：路线 B（ESP32-S3 / nRF52840 硬件中间人 Dongle）与路线 C（拆机 SWD 给 OM6623 刷自制固件）；相关硬件调研结论已归档备查。
- **指针控制**：引入 [xhugoliu/clickey](https://github.com/xhugoliu/clickey) 的分层区域裁剪思路，解决遥控器作为独立电脑输入设备时移动指针的痛点。

## 文档索引

- [硬件与协议探底档案](docs/hardware-dossier.md) — 设备指纹、主控芯片证据链、外设盘点、86 字节 HID Report Descriptor 拆解、9 个 GATT 服务全景、ATVV 限制与待测清单。
- [架构路线与交互构想](docs/architecture-and-ideas.md) — 路线取舍、相对 `remote-mic-app` 的扩展空间、13 键类 ZMK 状态机构想，以及与 `Clickey` 结合的指针方案分析。
- [讨论记录（2026-12-21）](docs/notes/2026-12-21-hardware-recon.md) — 初始硬件摸底、方向收敛与项目定名纪要；后续有价值的讨论按日期记录在 `docs/notes/` 下。

## 下一步

1. 编写极简 macOS `IOHIDManager` 原始报告探针，实测 13 键的真实 2KRO / 3KRO 无冲与鬼影矩阵（决定能否做自由 Combo 并击）。
2. 完成非破坏性外设核验（Type-C 是否纯供电、`2BED` 插拔充电字节变化、红外发射管行为、NFC 标签可写性）。
3. 拍板指针控制集成方式（联动扩展 `Clickey` vs 在 `Keymote` 内原生移植 Clickey 纯逻辑引擎 + Swift Overlay）。

## License

[MIT](./LICENSE)
