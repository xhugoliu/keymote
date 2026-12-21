# Keymote

把 **小米蓝牙遥控器 2 Pro (`RC003`)** 改造成面向 macOS 的单手无线输入设备（支持冬天揣口袋盲操）：围绕 **13 键 1KRO 分层状态机**、**屏幕实时视觉提示（无焦点 HUD / 虚拟键盘 / 微工具）**、**App-Aware 自动切层** 与 **第三方语音输入法唤醒**，并预留内置网格指针工具。

> 当前阶段：**硬件探底已完成，处于交互脑暴与架构沉淀阶段（尚未开始正式代码实现）**。

## 当前范围与约束

- **技术路线**：采用 **路线 A（零拆机 / 零刷机，macOS 原生宿主端引擎）**，前期仅适配 macOS；暂不考虑硬件 Dongle（路线 B）和拆机刷固件（路线 C）。
- **已验证硬件边界**：13 键全部原生可读但固件为 **严格 `1KRO`**（见 [实测报告](docs/experiments/2026-12-21-hid-matrix-report.md)），底部 Type-C 为 **纯充电口**；因此交互模型全面转向单拇指 1KRO 友好的模态层、`&osl`/Leader 前缀、App-Aware 自动切层与屏幕视觉提示。
- **输入分工**：文字以唤醒第三方语音输入法为主，必要时唤出屏幕虚拟键盘（修饰键支持粘滞/锁定/释放）；指针采用**内置纯 Swift 网格指针**（不联动外部 Clickey，低优先级）。

## 文档索引

- [硬件与协议探底档案](docs/hardware-dossier.md) — 设备指纹、主控芯片证据链、外设盘点、86 字节 HID Report Descriptor 拆解、9 个 GATT 服务全景、ATVV 限制与实测清单。
- [架构路线与交互构想](docs/architecture-and-ideas.md) — 路线取舍、真实使用画像、13 键 1KRO 状态机与 HUD/虚拟键盘/内置指针架构。
- [脑暴灵感池](docs/brainstorm-ideas.md) — 跨项目借鉴（`Touckey` / `Clickey` / `FilmWM` / `P31n` / `KeyPulse`）与口袋盲操发散点子汇总。
- [社区项目巡礼与创意拆解](docs/community-references.md) — 除 `SayAll` 外 10+ 款 `RC003` 开源项目（含冷门创意项目）的独特交互与工程思路摘录。
- [讨论记录（2026-12-21）](docs/notes/2026-12-21-hardware-recon.md) — 初始硬件摸底、1KRO 实测、方向收敛与脑暴纪要；后续有价值的讨论按日期记录在 `docs/notes/` 下。

## 工具：可视化 HID 并发与鬼影探针

用于实测并追溯 `RC003` 的 13 键边沿、多键并发能力与鬼影边界（已完成实机验证，结论归档于 [2026-12-21-hid-matrix-report.md](docs/experiments/2026-12-21-hid-matrix-report.md)）：

```sh
./Tools/HIDProbe/build.sh
open "dist/Keymote HID Probe.app"
```

- 左侧为按真实面板比例绘制的 `RC003` 交互示意图，实时点亮当前按下的键与 HID 槽位（`Slot 0 / 1 / 2`）；
- 右侧分 4 阶段引导：单键体检 → 精选双键 2KRO + 13×13 实时矩阵热力图（自动跳过原厂蓝牙配对键 `Home + Menu`）→ 三键并发与 L 形鬼影探测 → 一键导出脱敏报告到 `docs/experiments/`；
- 默认开启「防误触屏蔽原生键」（通过 `hidutil` 仅对 `RC003` 临时屏蔽 Power/音量/回车/TV/F5，退出自动恢复）。

## 下一步

1. 继续补充与筛选 [脑暴灵感池](docs/brainstorm-ideas.md)，不急于定死方案，先把有价值的交互思路沉淀下来。
2. 敲定 **Phase 1 口袋盲操 MVP** 的 13 键默认层草图、声明式配置格式（如 TOML）与无焦点 HUD 形态。
3. （可选，非阻塞）后续写 BLE 模块时顺手补测 `2BED` 插拔充电字节，以及红外/NFC 彩蛋核验。

## License

[MIT](./LICENSE)
