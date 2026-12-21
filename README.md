# Keymote

把 **小米蓝牙遥控器 2 Pro (`RC003`)** 改造成面向 macOS 的键盘级单手无线输入设备：结合 **QMK/ZMK 风格的层 / 并击 / Hold-Tap 状态机**、**ATVV 原始语音流**，以及 **类 Clickey 分层网格指针控制**。

> 当前阶段：**硬件探底与架构设计沉淀（尚未开始正式代码实现）**。

## 当前范围与约束

- **技术路线**：采用 **路线 A（零拆机 / 零刷机，macOS 原生宿主端引擎）**，前期仅适配 macOS。
- **暂不考虑**：路线 B（ESP32-S3 / nRF52840 硬件中间人 Dongle）与路线 C（拆机 SWD 给 OM6623 刷自制固件）；相关硬件调研结论已归档备查。
- **指针控制**：引入 [xhugoliu/clickey](https://github.com/xhugoliu/clickey) 的分层区域裁剪思路，解决遥控器作为独立电脑输入设备时移动指针的痛点。

## 文档索引

- [硬件与协议探底档案](docs/hardware-dossier.md) — 设备指纹、主控芯片证据链、外设盘点、86 字节 HID Report Descriptor 拆解、9 个 GATT 服务全景、ATVV 限制与实测清单。
- [架构路线与交互构想](docs/architecture-and-ideas.md) — 路线取舍、真实使用画像、13 键 1KRO 状态机与 HUD/虚拟键盘/内置指针架构。
- [脑暴灵感池](docs/brainstorm-ideas.md) — 跨项目借鉴（`Touckey` / `Clickey` / `FilmWM` / `P31n` / `KeyPulse`）与口袋盲操发散点子汇总。
- [讨论记录（2026-12-21）](docs/notes/2026-12-21-hardware-recon.md) — 初始硬件摸底、1KRO 实测、方向收敛与脑暴纪要；后续有价值的讨论按日期记录在 `docs/notes/` 下。

## 工具：可视化 HID 并发与鬼影探针

在动手写键位引擎之前，先用原生 SwiftUI 探针验证 `RC003` 的 13 键边沿、2KRO/3KRO 并发能力与鬼影边界：

```sh
./Tools/HIDProbe/build.sh
open "dist/Keymote HID Probe.app"
```

- 左侧为按真实面板比例绘制的 `RC003` 交互示意图，实时点亮当前按下的键与 HID 槽位（`Slot 0 / 1 / 2`）；
- 右侧分 4 阶段引导：单键体检 → 精选双键 2KRO + 13×13 实时矩阵热力图（自动跳过原厂蓝牙配对键 `Home + Menu`）→ 三键并发与 L 形鬼影探测 → 一键导出脱敏报告到 `docs/experiments/`；
- 默认开启「防误触屏蔽原生键」（通过 `hidutil` 仅对 `RC003` 临时屏蔽 Power/音量/回车/TV/F5，退出自动恢复）。

## 下一步

1. 运行 `Keymote HID Probe.app` 实测 13 键的真实 2KRO / 3KRO 无冲与鬼影矩阵，并导出报告至 `docs/experiments/`。
2. 完成非破坏性外设核验（Type-C 是否纯供电、`2BED` 插拔充电字节变化、红外发射管行为、NFC 标签可写性）。
3. 拍板指针控制集成方式（联动扩展 `Clickey` vs 在 `Keymote` 内原生移植 Clickey 纯逻辑引擎 + Swift Overlay）。

## License

[MIT](./LICENSE)
