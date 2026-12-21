# 架构路线与交互构想

## 1. 路线决策

| 路线 | 形态 | 当前决策 | 理由与备忘 |
| --- | --- | --- | --- |
| **路线 A** | 零拆机，macOS 原生宿主引擎（Swift `IOHIDManager` + `CoreBluetooth`） | **✅ 选定（前期仅 macOS）** | 零硬件破坏、保留 1.2 µA 原厂省电、macOS 原生拿到全部 13 键原始 HID 报告（无 Windows `kbdhid` 吞键问题）、完全契合现有 Swift 工具链（`filmwm` / `p31n-insight`） |
| 路线 B | 硬件中间人 Dongle（nRF52840 / ESP32-S3 做 BLE Central → USB HID + UAC） | ⏸ 暂不考虑 | 跨平台免驱和可控连接参数有吸引力，但多带硬件且改不了原厂 60s HTT 限制；等路线 A 交互跑透后再评估 |
| 路线 C | 拆壳 J-Link SWD 给 `OM6623` 刷自制固件 | ⏸ 暂不考虑 | 调研已证实**不能直接刷 ZMK**（`onmicro/zephyr` 仅 2023 年旧上游 fork，无公开 OM662x BLE 移植；社区方案如 `zxcirr/freeink` 是 OnMicro BSD-3 C SDK + 闭源 BLE ROM 库 + GCC 12.3.1），且存在卡扣损壳、eFuse SWD 读保护、OM6623 vs OM6626 差异等高沉没成本 |

---

## 2. 为什么不用 `HD838A/remote-mic-app`，以及 Keymote 要榨干什么

`remote-mic-app`（SayAll）已经把 ATVV 音频解码和基础按键映射做得很完整，但面向大众定位导致其输入模型对 QMK/ZMK 重度用户来说过于扁平：

1. **按键模型扁平**：只支持单键的单击/双击/长按，没有 **Layer（瞬时层 `&mo` / 长按切层 `&lt` / 锁层）**、没有 **Hold-Tap 修饰 (`&mt`)**、没有 **多键并击（Combo）**，也没有面向单手握持的模态切换。
2. **缺少指针闭环**：把遥控器当真正独立的桌面输入设备（例如靠在椅背上单手操作 Mac、浏览/评审代码/配合语音 Vibe Coding），**指针移动与点击绕不过去**；仅靠方向键慢速挪鼠标体验极差。
3. **语音管线耦合重**：强绑定“虚拟声卡 + 模拟 `Fn` 触发第三方语音输入法”，而底层其实直接就能拿到 16 kHz PCM 流（后续可以保留虚拟麦兼容，也可以直喂本地 ASR / Agent / 语音命令）。
4. **生态联动缺失**：已有自研的 [filmwm](https://github.com/xhugoliu/filmwm)（带 `filmwmctl` Unix Socket CLI）、[clickey](https://github.com/xhugoliu/clickey)（分层网格指针）和 [keypulse](https://github.com/xhugoliu/keypulse)（物理按键遥测），可以拼成一整套统一体验。

---

## 3. 核心模块构想（macOS 路线 A）

### 3.1 输入采集层（Zero-Driver Raw HID + BLE）
- **HID 通道 (`IOHIDManager`)**：
  - 匹配 `VID=0x2717, PID=0x32B8`，直接读取 Report ID `0x01` 的 3×16-bit 原始槽位，得到精确物理边沿（press/release + mach timestamp）。
  - 优先采用独占打开（seize）或精准事件抑制，避免 `Power`/`Voice(F5)`/`TV`/`Vol±`/`OK` 泄漏给系统原生响应。
- **BLE 通道 (`CoreBluetooth`)**：
  - 管理 `AB5E0001` ATVV 语音流（独立解码管线，后续专门排查 4%–16% 丢包根因）；
  - 订阅 `180F` 的 `2A19` 电量与 `2BED` 充电/外接电源状态。

### 3.2 面向 1KRO 与单拇指的类 ZMK 状态机引擎（已根据 2026-12-21 实测收敛）

2026-12-21 实测证实 `RC003`（`FW 2671`）为**严格 `1KRO`**（详见 [HID 矩阵实测报告](experiments/2026-12-21-hid-matrix-report.md)）。这直接划清了交互设计的边界：

- **明确放弃（1KRO 物理/固件不支持）**：
  - ❌ 物理并发并击（`&combo` 同时按两键）；
  - ❌ 按住切层（`&mo` / `&lt` 按住 A 键同时按 B 键）；
  - ❌ 按住修饰键（`&mt` 按住 A 当 Cmd 同时按 B）。
- **天然契合 1KRO + 单拇指握持的核心机制**：
  1. **模态锁层（`&to` Layer Lock）+ 轻量 HUD**：遥控器握在单手里本来就只有一根大拇指，无需“左手按住、右手敲击”。通过专用切换键（或双击/长按）在几个高频模态层间切换，并用极轻的无焦点屏幕 HUD 提示当前层。
  2. **一次性层（`&osl` One-Shot Layer）与 Leader Key 时序前缀**：点一下前置键松手 → 在时间窗口（如 600 ms）内再点下一键触发命令并自动回到原层。不需要任何双键并发，却能把下排 3 颗键变成 3 棵干净的 2 步命令树（单手拇指体验甚至优于按住切层）。
  3. **单键多态（Tap / Double-Tap / Hold / Repeat）**：实测 13 颗键 Down/Up 边沿 100% 精准，支持单击、双击、长按和按住连发（方向键/音量键）。
  4. **App-Aware 前台应用自动切层（宿主端独有优势）**：监听 `NSWorkspace.frontmostApplication`，不同应用自动落到最顺手的默认层（浏览器 → 滚动/标签页/指针；IDE/终端 → AI 语音/确认/撤销/审批；播放器 → 进度/倍速/音量；联动 `filmwmctl` → 窗口平铺流切换）。
  5. **Clickey 指针层（100% 纯 1KRO，零受影响）**：Clickey 的每一步裁剪原本就是严格的顺序单键点击，与 `RC003` 的 1KRO 特性完全契合。

### 3.3 指针控制：与 `Clickey` 结合的深度分析

参考 [xhugoliu/clickey](https://github.com/xhugoliu/clickey) 的核心设计（`src/lib/core/engine.ts`、`docs/architecture.md`），`Clickey` 的本质是一个极干净的**纯函数递归区域裁剪引擎**：
- 支持 `single`（单步 `rows × cols` 网格）和 `combo`（两段轴向 `1×N` 列 → `N×1` 行）；
- 内建 `undo`、`cancel`、`directClick`、`switchAction`（左键/右键/中键/仅移动/两段式拖动/双击/修饰键点击）、`nudge` 像素微调、`nextMonitor` 多屏轮换，以及平滑贝塞尔鼠标移动。

#### 难点与破局：30 键键盘几何 → 13 键遥控器几何
`Clickey` 默认配置面向 30 键键盘（`15×15` combo + `3×5` single），直接套到 13 键遥控器会水土不服。但结合 `RC003` **真实的物理按键布局**（上方 5 键十字盘 + 下方 3×2 竖排 6 键），有三种极顺手的网格拓扑值得原型对比：

1. **方案 1：下排 6 键做 `3×2` 单步网格或 `combo(1×6, 6×1)`，上排 D-Pad 全程留给微调与确认**
   - 下排 6 键：`Back / Home / Menu / Vol+ / Vol- / TV`；
   - **`combo(1×6, 6×1)`**：第 1 轮（2 下）缩为 `1/36`（2560×1440 → 426×240 px），第 2 轮（2 下）缩为 **`1/1296`（71×40 px）**；
   - **`3×2` `single`**：与下排 6 键的物理位置 1:1 对齐，每下缩为 `1/6`，4 下同样达到 `1/1296`，几乎不需要读字母标签；
   - 全程 `Up/Down/Left/Right` 可随时微调、`OK` 随时直达点击、`Power`/`Voice` 取消或切动作。
2. **方案 2：纯拇指 5 键「轴向二分法（Binary Bisection）」（`keynav` / `warpd` 风格）**
   - 拇指完全不用离开 D-Pad 舒适区：`Left` 裁左半、`Right` 裁右半、`Up` 裁上半、`Down` 裁下半、`OK` 直接点击、`Back` 撤销、`Menu` 切换动作（左/右/拖拽）、`Vol±` 切多屏或调节微调步长。
   - **最大优势**：**完全零视觉读标签负担**，靠方向直觉连续 5–7 下点按即可把 2K 屏缩到 ~40 px 内，对靠在椅背上远距离看屏幕极其友好。
3. **方案 3：混合两段式（粗定位用下排 6 键 `3×2`，精定位无缝接 D-Pad 二分/微调）**
   - 前 2 下用 `3×2` 快速把目标圈进 1/36 区域，后面只动拇指在 D-Pad 上二分或微调 + `OK` 点击，兼顾少按键次数与零读字负担。

#### 工程落地两种路径对比（待后续拍板）

| 维度 | 路径 1：扩展 `Clickey`（多 Profile + 本地 IPC） | 路径 2：在 `Keymote` 内原生移植 Clickey 纯逻辑引擎 + Swift Overlay |
| --- | --- | --- |
| 复用度 | 100% 复用 Clickey 的贝塞尔平滑移动、两段拖拽、多屏与设置页 | 仅移植 ~150 行核心裁剪算法，Overlay 与鼠标执行用纯 Swift `AppKit`/`CoreGraphics` |
| 与 `P31n` 冲突 | 需改造 Clickey 支持多 Profile，避免覆盖键盘的 `15×15` 配置 | 天然完全独立，零干扰 |
| 架构与延迟 | 跨进程 IPC（如 Unix Socket，类似 `filmwmctl`）+ Tauri WebView 进程 | 单进程纯 Swift 原生 `NSWindow` + `CALayer`，体积极轻、零进程间延迟 |
| Secure Input 免疫 | Clickey 依赖全局键盘热键会受 macOS 安全输入影响（走 IPC 可绕过） | 遥控器走 `IOHIDManager` 原始报告，天然绕开键盘热键拦截 |
| 扩展轴向二分模式 | 需同时改 Clickey TS Core + Rust + UI | 直接在 Swift 状态机里自由实验多种遥控器专属拓扑（`3×2` / 二分 / 混合） |

> 初步倾向：前期快速验证手感和拓扑（`3×2` vs 轴向二分）在纯 Swift 里迭代最快；如果最终发现非常依赖 Clickey 的完整设置页和拟人贝塞尔轨迹，再给 Clickey 开一个 `clickeyctl` / Unix Socket IPC 也不迟——两者底层 `Region` 数学模型完全同源。
