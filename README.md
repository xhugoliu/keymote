<a id="zh"></a>

# Keymote

<p align="center"><a href="#en">English</a></p>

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
- [智能体与开发指南](AGENTS.md) — 当前阶段边界、文档事实层级、不可妥协的硬件/系统约束与探针构建命令。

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

## 许可证

[MIT](./LICENSE)

---

<a id="en"></a>

# Keymote

<p align="center"><a href="#zh">简体中文</a></p>

Turn a **Xiaomi Bluetooth Remote 2 Pro (`RC003`)** into a ZMK-inspired one-handed wireless input device for macOS (designed for eyes-free pocket operation in winter): built around a **13-key 1KRO layered state machine**, **live on-screen visual cues (non-activating HUD / virtual keyboard / micro-tools)**, **app-aware automatic layer switching**, and **third-party voice input triggering**, with a built-in grid pointer planned as a companion tool.

> Current phase: **Hardware reconnaissance is complete; currently in interaction brainstorming and architecture crystallization (before formal implementation begins)**.

## Scope & Constraints

- **Technical approach**: **Path A (zero disassembly / zero reflashing, native macOS host engine)**, targeting macOS first; hardware dongles (Path B) and firmware reflashing (Path C) are out of scope for now.
- **Verified hardware limits**: All 13 keys are natively readable, but the stock firmware is **strictly `1KRO`** (see [test report](docs/experiments/2026-12-21-hid-matrix-report.md)), and the bottom USB-C port is **charge-only**. Accordingly, the interaction model centers on single-thumb, 1KRO-friendly modal layers, `&osl`/Leader prefixes, app-aware layer switching, and on-screen visual cues.
- **Input division**: Text entry primarily triggers a third-party voice input method, falling back to an on-screen virtual keyboard when needed (with sticky/locked/released modifiers); pointer control uses a **built-in pure Swift grid pointer** (decoupled from Clickey, lower priority).

## Documentation Index

- [Hardware & Protocol Dossier](docs/hardware-dossier.md) — Device fingerprint, SoC evidence chain, peripheral inventory, 86-byte HID Report Descriptor breakdown, full overview of 9 GATT services, ATVV limits, and test checklist.
- [Architecture & Interaction Ideas](docs/architecture-and-ideas.md) — Path trade-offs, real-world usage profiles, 13-key 1KRO state machine, and HUD / virtual keyboard / built-in pointer architecture.
- [Brainstorm Vault](docs/brainstorm-ideas.md) — Cross-project takeaways (`Touckey` / `Clickey` / `FilmWM` / `P31n` / `KeyPulse`) and pocket eyes-free ideas.
- [Community References](docs/community-references.md) — Interaction and engineering highlights from 10+ open-source `RC003` projects beyond `SayAll` (including lesser-known creative hacks).
- [Discussion Notes (2026-12-21)](docs/notes/2026-12-21-hardware-recon.md) — Initial hardware recon, 1KRO testing, direction convergence, and brainstorming notes; future discussions are archived by date under `docs/notes/`.
- [Agent & Contributor Guide](AGENTS.md) — Current phase gate, documentation truth hierarchy, frozen hardware/macOS constraints, and probe build commands.

## Tool: Visual HID Concurrency & Ghosting Probe

Built to test and trace `RC003` 13-key edges, multi-key concurrency, and ghosting limits on real hardware (verification completed and archived in [2026-12-21-hid-matrix-report.md](docs/experiments/2026-12-21-hid-matrix-report.md)):

```sh
./Tools/HIDProbe/build.sh
open "dist/Keymote HID Probe.app"
```

- Left panel renders a true-to-scale interactive `RC003` diagram, highlighting pressed keys and HID slots (`Slot 0 / 1 / 2`) in real time;
- Right panel walks through 4 stages: single-key health check → curated 2KRO pair tests + live 13×13 matrix heatmap (automatically skipping the stock Bluetooth pairing combo `Home + Menu`) → 3-key concurrency and L-shaped ghosting detection → one-click redacted report export to `docs/experiments/`;
- Enables native key suppression by default (temporarily remaps Power / Volume / Enter / TV / F5 on `RC003` only via `hidutil`, restoring automatically on exit).

## Next Steps

1. Keep expanding and pruning the [Brainstorm Vault](docs/brainstorm-ideas.md) to capture strong interaction ideas before locking down the design.
2. Finalize the **Phase 1 Pocket MVP** 13-key default layer sketch, declarative config format (e.g., TOML), and non-activating HUD form factor.
3. (Optional, non-blocking) When building the BLE module, verify `2BED` plug/unplug charging byte behavior and check IR/NFC details.

## License

[MIT](./LICENSE)
