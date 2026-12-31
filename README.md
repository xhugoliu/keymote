<a id="zh"></a>

<p align="center">
  <img src="Sources/KeymoteApp/Resources/Icons/keymote-app-icon.svg" width="96" height="96" alt="Keymote" />
</p>

<h1 align="center">Keymote</h1>

<p align="center">
  把 <strong>小米蓝牙遥控器 2 Pro (<code>RC003</code>)</strong> 变成 macOS 原生单手无线控制器<br />
  <sub>零拆机 · 严格 1KRO 状态机 · 四大内置交互工具 · 多麦源 / BLE 无线麦 · 原生 GUI + JSONC 热重载</sub>
</p>

<p align="center">
  <strong>简体中文</strong> · <a href="#en">English</a>
  &nbsp;&nbsp;|&nbsp;&nbsp;
  <code>macOS 14+</code> · <code>Swift 6</code> · <code>MIT</code>
</p>

> **当前状态（`v1.0.0`）**：macOS 全量核心能力（1KRO 3 层默认预设、应用自动切层、全屏总览、四大内置交互工具、多麦源与 MIT 遥控器无线麦驱动、原生 CrAnE 设置窗口、分类图标自定义、中英双语界面、全量外部 JSONC 配置热重载、102 项 Swift Testing 单测与 GitHub Releases / Homebrew 分发）均已完备。当前聚焦 macOS 体验维护，跨平台适配欢迎社区贡献。

---

## 功能展示

### 全屏总览 (`Overview`)
长按 `电源键` 展开全屏 13 键三手势贝塞尔图谱，浏览全部层与工具，`OK` 直切/直启，`菜单` 直达对应设置页。

<p align="center">
  <img src="docs/assets/overview.webp" alt="Keymote 全屏总览" width="840" />
</p>

### 网格指针 (`Grid Pointer`)
`OK` 长按进入 6 级 `2×2` 四叉树与 `3+2+1` 矢量箭头裁剪；大目标 2 步即可按 `OK` 提前直达，小目标逐级精准命中，支持右键菜单与两段式平滑拖拽。

<p align="center">
  <img src="docs/assets/grid-pointer.webp" alt="Keymote 网格指针交互演示" width="840" />
</p>

### 无焦点虚拟键盘 (`Virtual Keyboard`)
`TV` 单击呼出 5 页 10×5 正交键帽面板，不抢焦点直接发组合键：支持物理长按直出左右粘滞/锁定/叠加修饰键（`⌘A` / `⌘C` / `⌘V` / `⇧⌘Z`）、中英标点实时切换、成对符号自动置中与 `F1–F20` 系统控制。

<p align="center">
  <img src="docs/assets/virtual-keyboard.webp" alt="Keymote 虚拟键盘交互演示" width="840" />
</p>

### D-Pad 快捷工具盘 (`Tool Palette`)
`TV` 双击呼出分组卡片面板（系统 / 窗口 / 常用应用 / 音画与输入），支持十字盘导航、翻组与保持打开连发。

<p align="center">
  <img src="docs/assets/tool-palette.webp" alt="Keymote 快捷工具盘交互演示" width="840" />
</p>

### 原生 CrAnE 设置窗口 (`Settings`)
三组可展开树状侧栏、纸面交互式 `RC003` 展台、物理键直选防误触、四大工具可视化编辑与 6 分类图标/名称自定义。

<p align="center">
  <img src="docs/assets/settings.webp" alt="Keymote 原生 CrAnE 设置窗口" width="840" />
</p>

### 菜单栏控制中心与多麦源 (`Menu Bar & Voice`)
实时切层、跟随系统 / 物理麦 / RC003 无线麦切换、BLE 电量与充电状态、悬浮状态胶囊与配置热重载。

<p align="center">
  <img src="docs/assets/menubar-voice.webp" alt="Keymote 菜单栏控制中心与多麦源" width="840" />
</p>

---

## 核心特性

### 1. 面向单手盲操的 1KRO 独立层引擎
- **零拆机原厂直连**：通过 macOS `IOHIDDevice + IOHIDManager` 双路去重读取 `RC003` 全部 13 颗原始按键，启动时自动通过 `hidutil` 仅对遥控器屏蔽系统原生行为，退出自动恢复。
- **按需零延迟消歧**：各层完全独立不穿透，单键支持 `单击` / `双击` / `长按（单次触发 / 连发 / 持续态）`，纯单击与持续态 0ms 响应；蓝牙断连、系统休眠或退出自动释放所有按键与修饰键，杜绝卡键。
- **开箱 3 层预设 + 零模式应用自动切层**：
  - 无需在“手动锁层 / 自动切层”间来回切换：切入主流浏览器（Safari / Chrome / Arc / Dia / Edge / Firefox / Brave / Vivaldi / Opera / Orion / Zen / Comet）自动切入 **标签** 层，切入主流影音应用（Apple Music / Apple TV / Podcasts / QuickTime / Spotify / IINA / VLC / Infuse / mpv / 网易云音乐 / QQ 音乐 / 哔哩哔哩）自动切入 **影音** 层，未命中应用维持当前层；随时可按 `电源` 自由切换。
  - **5 方位悬浮 HUD 状态胶囊**（`顶 / 底 / 左 / 右 / 中`，默认底部），平时完全静默，切层/切麦/触发离散动作时轻闪反馈。

| 全局锚点 / 层 | 核心职责与高频键位 |
| --- | --- |
| **跨层全局锚点** | `电源` 单击切层 / 长按全屏总览 · `语音` 短按双击 `fn` / 双击切麦源 / 长按 `fn` 说话 · `OK` 长按网格指针 · `TV` 单击虚拟键盘 / 双击工具盘 / 长按原生 `⌘Tab` 应用切换 |
| **`窗口`（底座）** | 120 Hz 平滑光标、同应用切窗（`⌘\``）、启动台、`⌘Q`（420ms 防误触）、`Esc` / `⌘H` / 调度中心、`⌘Tab` / 聚焦搜索、桌面空间切换（`⌃←/→`）与触控板级平滑滚屏 |
| **`标签`** | 标签页切换与关闭（`⌘⇧[` / `⌘⇧]` / `⌘W`）、后退前进与页内查找（`⌘[` / `⌘]` / `⌘F`）、刷新/新建/地址栏（`⌘R` / `⌘T` / `⌘L`）、翻页/回顶底与平滑滚屏 |
| **`影音`** | 0ms 系统音量与快退快进连发、`Space` 播停、`F` 全屏、`Esc` 退出全屏、`M` / 字幕 / 系统静音、后台全局曲目播控与评论区滚屏 |

### 2. 全屏总览与四大内置交互工具
所有全屏/悬浮工具均内置 **30 秒无操作自动退出**（任意按键自动续期，按住语音顺延不误退），无需强记复杂快捷键：
- **全屏总览 (`Overview`)**：长按 `电源键` 一屏查阅全部 **层** 与 **工具** 的 13 键三手势说明；`←/→`（或 `音±`）切换、`↑/↓` 跳组、`OK` 直接切层或启动工具、**`菜单` 直达设置窗口对应层/工具编辑页**、`返回/电源` 关闭不漏键。
- **网格指针 (`Grid Pointer`)**：`OK` 长按对称进/退；纯 Swift 移植递归四叉树引擎（默认 6 级 `2×2`、`1/4096` 精度、`3+2+1` 矢量箭头组合预览），内置左/右/双击/仅移动/两段式平滑拖拽 5 态动作与多屏切换，完全解耦外部工具。
- **无焦点虚拟键盘 (`Virtual Keyboard`)**：`TV` 单击打开、长按 `TV` 循环停靠 `底 → 顶 → 左 → 右`（持久化记忆）；`.statusBar` 紧凑浮窗不抢焦点、不遮挡中文输入法候选窗；提供 5 页 10×5 正交矩阵（输入 / 导航 / 符号与成对自动置中宏 / 原生 `Keypad` 小键盘 / `F1–F20` + 原生系统控制）、中英文标点实时渲染、左右可叠加三态修饰键栏（且 4 颗左修饰直绑 `返/主/音±` 长按）与 `菜单` 长按切中英。
- **D-Pad 快捷工具盘 (`Tool Palette`)**：`TV` 双击呼出居中分组卡片面板（默认 `系统 / 窗口 / 常用应用 / 音画与输入` 4 组共 27 项），支持十字盘网格导航、`Vol±` 切组、`OK` 执行（可按卡片配置自动关闭或保持打开连发如音量/亮度/空间）、`主页` 强制保持打开连续触发与 `菜单` 切屏。
- **原生 `⌘Tab` 应用切换 (`App Switcher`)**：`TV` 长按呼出并保持 macOS 原生 `⌘Tab` 图标条，支持方向键/音量键连发选择、`OK` 切入、`主页` 隐藏（`⌘H`）、`返回` 取消，异常退出自动发送 `Esc` 并释放 `⌘` 绝不卡键。

### 3. 多麦源选择与可选遥控器无线麦 (`KeymoteMic.driver` · MIT)
- **多麦源无缝切换**：自由切换 **`跟随系统（当前默认麦）`**、**`遥控器麦`** 或任意物理麦克风（耳机 / 音频眼镜 / 桌面麦）；默认采用 **会话级临时切麦并自动恢复**，平时绝不占用系统默认麦，不影响会议与通话（亦支持「仅驱动虚拟麦」模式）。
- **零依赖外部语音生态**：不强绑自研 ASR，默认开箱适配 macOS 听写、微信输入法、Wispr Flow、Typeless 等主流语音输入法，支持区分左右的纯修饰键自定义热键。
- **RC003 BLE ATVV 无线麦 & 电量**：原生 `CoreBluetooth` 接入 ATVV v1.0（16 kHz 无帧头 IMA-ADPCM 解码、50%–400% 增益、`pre-roll` / `drain` 保护、HTT 约束与 60s 倒计时）及 `2A19` / `2BED` 电量与充电状态；配套 100% 洁净自研 MIT CoreAudio HAL 驱动 `Drivers/KeymoteMic/`（`Keymote Remote Mic`）。

### 4. 原生 CrAnE 极简设置窗口 + 图标体系 + 双语界面
- **三组可展开树状侧栏（7 大入口）**：**映射与工具**（可展开「按键与层」、可展开「工具」直达四大工具编辑器、「应用规则」）、**输入与语音**（「手感与时序」、「语音」）、**系统与配置**（「通用与外观」、「配置与安全」）。开窗期间进入 Dock 与 `⌘Tab`，`⌘W` 静默回落菜单栏后台，仅 `⌘Q` 退出。
- **全量可视化编辑**：自适应纸面交互式 `RC003` 选键展台 + 物理遥控器直选防误触 + 1KRO 延迟提示 + 左右区分/纯修饰键双轨录制器 + 网格指针实时缩放画布 + 虚拟键盘交互键帽矩阵 + 工具盘卡片编排与一键真机预览。
- **统一图标分类与自定义外观**：全项目整理为 4 级图标体系（品牌与 13 颗物理键 SVG / 导航 Chrome / 内置默认图标 / 6 分类 × 12 枚精选 SF Symbol 图标库），支持自定义任意 **层** 与 **四大工具** 的显示名称与图标，并实时同步至设置侧栏、总览、悬浮胶囊、菜单栏与浮层。
- **中英双语热切换**：支持 `系统默认 / 简体中文 / English` 实时切换（非简体中文统一兜底英文），偏好独立存储于 `UserDefaults`，不污染配置文件。

### 5. 100% 外部声明式 JSONC 配置与热重载
- 配置文件位于 `~/.config/keymote/config.jsonc`（支持 `KEYMOTE_CONFIG` 环境变量），零三方依赖 **JSONC**（支持注释与尾逗号）+ 自动导出伴生 **`keymote.schema.json`**，方便 VS Code / Cursor / Zed 与 AI Agent 补全和校验。
- 默认 `extends: "builtin:default"` 增量覆盖 + `templates` 共享模板（也支持 `extends: "none"` 从零定义）；GUI 编辑通过 `ProfilePatchEncoder` 280ms 防抖自动写回最小增量 Diff（支持 50 步撤销/重做，首次覆盖含手写注释或语法错误文件前提示并自动生成 `.bak` 备份）。
- 父目录监听 + 200ms 防抖 + SHA256 去重（免疫原子保存换 inode），报错自动回滚 Last-Known-Good；外部命令 `runCommand` 默认受菜单栏/设置安全总开关拦截保护；内置 `--validate-config [path] [--json]` 与 `--print-schema` 无头 CLI。

---

## 安装与快速开始

- **系统**：macOS 14.0+（Apple Silicon / `arm64`）
- **硬件**：小米蓝牙遥控器 2 Pro（`RC003`，通过系统蓝牙常规配对即可）

### Homebrew（推荐）

```bash
brew tap xhugoliu/tap
brew trust xhugoliu/tap
brew install --cask --no-quarantine xhugoliu/tap/keymote
```

该命令会安装 `/Applications/Keymote.app` 并自动将 `keymote` CLI 软链接至 `/opt/homebrew/bin/keymote`（可用于 `keymote --validate-config`、`keymote --print-schema`、`keymote --version`）。后续升级可执行 `brew upgrade --cask keymote`。

### GitHub Releases（DMG / ZIP）

从 [GitHub Releases](https://github.com/xhugoliu/keymote/releases/latest) 下载 `Keymote-v*-arm64.dmg`（或 `.zip`），将 `Keymote.app` 拖入 `/Applications`，并按需清除 ad-hoc 签名版本的 Gatekeeper 隔离属性：

```bash
xattr -dr com.apple.quarantine /Applications/Keymote.app
```

### 可选：安装遥控器无线麦驱动（`KeymoteMic.driver`，MIT）

如需使用 `RC003` 内置麦克风（ATVV 无线麦），直接运行 `Keymote.app` 内置的免编译安装脚本即可（也可在设置 → 语音中一键复制）：

```bash
/Applications/Keymote.app/Contents/Resources/Drivers/install-mic-driver.sh
# 卸载驱动：/Applications/Keymote.app/Contents/Resources/Drivers/uninstall-mic-driver.sh
```

### 从源码构建（仅需 Apple Command Line Tools，无需完整 Xcode）

```bash
# 1. 首次运行：在登录钥匙串创建本地自签证书（"Keymote Local Dev"），避免重编掉系统权限
./scripts/setup-codesign.sh

# 2. 运行 102 项单测、Release 编译、内嵌驱动、签名并安装拉起 /Applications/Keymote.app
./scripts/build-app.sh --install --launch

# 仅运行单元测试（KeymoteCoreTests 79 项 + KeymoteMacTests 23 项）
swift test --enable-swift-testing --disable-xctest

# 重新程序合成全部中英双语展示图与动图（需 `brew install webp`）
./scripts/generate-showcase.sh
```

> **首次权限引导**：启动后点击菜单栏遥控器图标，按提示为 `/Applications/Keymote.app` 授予 **输入监控** 和 **辅助功能** 权限并重启一次；如需使用遥控器内置麦克风或读取 BLE 电量，在选择「遥控器麦」时授予 **蓝牙** 权限。后续使用同一本地证书重装不会丢失权限。

### 应用内更新

**设置 → 通用与外观** 提供「检查更新」与每日静默自动检查（基于 GitHub Releases 上的 `latest.json`，遵循 macOS 系统代理设置，网络抖动自动重试一次）。确认更新后自动下载、校验 SHA256 与代码签名并完成原地替换重启。ad-hoc 签名版本更新后如权限失效，在「系统设置 → 隐私与安全性」重新勾选即可。

---

## 已验证硬件边界

| 项目 | 实测结论 | 工程应对 |
| --- | --- | --- |
| **技术路线** | 零拆机、零刷固件（macOS 原生宿主端引擎） | 保留原厂低功耗与蓝牙直连，无硬件风险 |
| **按键并发** | 13 键全部原生可读，原厂固件 `FW 2671` 为 **严格 `1KRO`**（见 [实测报告](docs/experiments/2026-12-21-hid-matrix-report.md)） | 以模态层、单键多态、临时前缀与交互工具替代物理组合键 |
| **USB-C 接口** | 底部 Type-C 为 **纯充电口**（无 USB 数据枚举） | 全程走 BLE HID + GATT |
| **原厂语音流** | ATVV v1.0 16 kHz IMA-ADPCM，仅支持按住说话（HTT）且约 60s 上限 | 遥控器麦强制 HTT + 60s 倒计时保护；日常长录音优先走系统/物理麦 |

---

## 文档导航

### 核心设计规范
- [架构与数据结构规范](docs/v1-architecture-spec.md) — SwiftPM 三模块边界、统一 4 分类 `Action` 与工具解耦、4 级输入路由、默认键位表与演进边界。
- [外部声明式配置与热重载规范](docs/config-spec.md) — `config.jsonc` 扁平 DSL、预设合并与差分写回、JSON Schema、热重载回滚、CLI 与外部命令安全门控。
- [语音麦克风源与 ATVV 架构规范](docs/voice-mic-spec.md) — 多麦源会话级临时切麦恢复、`CoreBluetooth` ATVV / 电量管线与 MIT `KeymoteMic.driver` HAL 设计。
- [架构路线与交互构想](docs/architecture-and-ideas.md) — 技术路线取舍、口袋盲操场景画像、1KRO 状态机设计与阶段路线。

### 硬件调研与附带工具
- [硬件与协议探底档案](docs/hardware-dossier.md) — 设备指纹、主控芯片、86 字节 HID 描述符、9 个 GATT 服务与 ATVV 实测边界。
- [HID 矩阵实测报告](docs/experiments/2026-12-21-hid-matrix-report.md) — 13/13 单键通过与 0/22 并发验证归档；附带探针 `./Tools/HIDProbe/build.sh`。
- 参考与纪要：[脑暴灵感池](docs/brainstorm-ideas.md) · [社区项目巡礼](docs/community-references.md) · [历史纪要](docs/notes/2026-12-21-hardware-recon.md) · [开发与 Agent 指南](AGENTS.md)。

## 路线图

- **macOS 持续打磨（`v1.0.0` 已就绪）**：Phase 1–2 全部核心能力与 CI/CD、Homebrew 分发均已落地，后续围绕日常体验细节与稳定性持续演进，并保持配置 Schema 向下兼容。
- **跨平台与多设备扩展（欢迎外部贡献）**：`KeymoteCore` 保持纯 `Foundation` 零平台依赖并已预留 `primary` 逻辑主修饰键；因当前开发环境仅限 macOS，Windows / Linux 宿主适配及更多设备的 `DeviceProfile` 暂不主动推进，欢迎社区通过 Issue / PR 参与贡献。

## 许可证

[MIT](./LICENSE)

---

<a id="en"></a>

<p align="center">
  <img src="Sources/KeymoteApp/Resources/Icons/keymote-app-icon.svg" width="96" height="96" alt="Keymote" />
</p>

<h1 align="center">Keymote</h1>

<p align="center">
  Turn a <strong>Xiaomi Bluetooth Remote 2 Pro (<code>RC003</code>)</strong> into a native one-handed wireless controller for macOS<br />
  <sub>Zero Disassembly · Strict 1KRO Engine · 4 Built-in Interactive Tools · Multi-Source & BLE Voice · Native GUI + JSONC Hot-Reload</sub>
</p>

<p align="center">
  <a href="#zh">简体中文</a> · <strong>English</strong>
  &nbsp;&nbsp;|&nbsp;&nbsp;
  <code>macOS 14+</code> · <code>Swift 6</code> · <code>MIT</code>
</p>

> **Current Status (`v1.0.0`)**: All core macOS capabilities (1KRO 3-layer preset, one-shot app auto-switching, full-screen Overview, 4 built-in interactive tools, multi-source & MIT BLE wireless mic driver, native CrAnE GUI Settings, categorized icon customization, full bilingual i18n, external JSONC hot-reload, 102 Swift Testing unit tests, and automated GitHub Releases / Homebrew distribution) are complete and ready for daily use. Cross-platform contributions are welcome.

---

## Screenshots & Demos

### Full-Screen Overview
Hold `Power` for the full-screen 13-key 3-gesture Bézier map across all Layers & Tools; `OK` activates or launches, and `Menu` jumps straight to that item in Settings.

<p align="center">
  <img src="docs/assets/overview-en.webp" alt="Keymote Full-Screen Overview" width="840" />
</p>

### Grid Pointer
Hold `OK` for the 6-level `2×2` quadtree with `3+2+1` vector arrows — direct-click large targets in 2 steps with `OK`, zoom in for pixel-accurate clicks, right-click menus, and smooth two-stage drag & drop.

<p align="center">
  <img src="docs/assets/grid-pointer-en.webp" alt="Keymote Grid Pointer Demo" width="840" />
</p>

### Non-Activating Virtual Keyboard
Tap `TV` for a 5-page 10×5 orthographic panel that keeps editor focus — trigger sticky, locked, and stackable L/R modifier chords (`⌘A`, chained `⌘C`/`⌘V`, `⇧⌘Z`), live CN/EN punctuation, auto-centering pair macros, and `F1–F20` system controls.

<p align="center">
  <img src="docs/assets/virtual-keyboard-en.webp" alt="Keymote Virtual Keyboard Demo" width="840" />
</p>

### D-Pad Tool Palette
Double-tap `TV` for categorized action cards (System / Window / Apps / Audio & IME) with D-Pad navigation, group paging, and stay-open hold-repeat.

<p align="center">
  <img src="docs/assets/tool-palette-en.webp" alt="Keymote Tool Palette Demo" width="840" />
</p>

### Native CrAnE Settings Window
3-group expandable sidebar, interactive paper-surface `RC003` stage, live hardware key-pick, visual editors for all 4 tools, and 6-category custom icons & names.

<p align="center">
  <img src="docs/assets/settings-en.webp" alt="Keymote Settings Window" width="840" />
</p>

### Menu Bar & Voice Mic Routing
Quick layer switcher, System / physical / RC003 wireless mic routing, BLE battery status, floating HUD pill, and live config hot-reload.

<p align="center">
  <img src="docs/assets/menubar-voice-en.webp" alt="Keymote Menu Bar & Voice" width="840" />
</p>

---

## Key Features

### 1. Eyes-Free 1KRO Independent-Layer Engine
- **Zero-disassembly capture + native key shield**: Reads all 13 raw `RC003` keys via deduplicated `IOHIDDevice + IOHIDManager` callbacks while neutralizing macOS stock actions through device-scoped `hidutil UserKeyMapping` (automatically restored on exit).
- **Lazy zero-penalty disambiguation**: Layers are strictly independent with zero fallthrough. Every key supports `tap`, `doubleTap`, and `hold` (`trigger` / `repeat` / `continuous`), with 0ms response for pure tap and pure continuous bindings plus guaranteed anti-stuck-key cleanup on disconnect, sleep, or exit.
- **Out-of-the-box 3-layer preset + zero-mode app auto-switching**:
  - No "manual lock vs. auto" mode toggle to manage: activating mainstream browsers (Safari, Chrome, Arc, Dia, Edge, Firefox, Brave, Vivaldi, Opera, Orion, Zen, Comet) switches to **Tab**, activating mainstream media players (Apple Music, Apple TV, Podcasts, QuickTime, Spotify, IINA, VLC, Infuse, mpv, NetEase Cloud Music, QQ Music, Bilibili) switches to **Media**, and unmatched apps keep your current layer. Tap `Power` anytime to override manually.
  - **Configurable 5-position floating HUD pill** (`top / bottom / left / right / center`, default `bottom`) — silent at rest, flashing briefly on layer/mic switches or discrete actions.

| Global Anchors / Layer | Highlights |
| --- | --- |
| **Shared Anchors** | `Power` tap cycle / hold Overview · `Voice` tap `Fn×2` / double-tap cycle mic / hold `Fn` PTT · `OK` hold Grid Pointer · `TV` tap Virtual Keyboard / double-tap Tool Palette / hold native `⌘Tab` App Switcher |
| **`Window` (Base)** | 120 Hz smooth pointer, same-app window cycling (`⌘\``), Launchpad, `⌘Q` (420ms guard), `Esc` / `⌘H` / Mission Control, `⌘Tab` / Spotlight, Spaces (`⌃←/→`), and trackpad-phase smooth scrolling |
| **`Tab`** | Tab switching & close (`⌘⇧[` / `⌘⇧]` / `⌘W`), Back/Forward & Find (`⌘[` / `⌘]` / `⌘F`), Reload / New Tab / Address Bar (`⌘R` / `⌘T` / `⌘L`), PageUp/Down, Home/End & smooth scrolling |
| **`Media`** | 0ms system volume & seek repeat, `Space` play/pause, `F` fullscreen, `Esc` exit fullscreen, `M` / captions / system mute, background global media transport & comment scrolling |

### 2. Full-Screen Overview & 4 Built-in Interactive Tools
All overlays share a unified **30-second idle auto-dismiss** (refreshed on any remote key and deferred while holding Voice PTT):
- **Full-Screen Overview (`Overview`)**: Hold `Power` to inspect all **Layers** and **Tools** in a single 13-key 3-gesture Bézier diagram; browse with `←/→` (`Vol±`), jump groups with `↑/↓`, activate/launch with `OK`, press **`Menu` to deep-link directly to that Layer or Tool in Settings**, and dismiss cleanly with `Back` / `Power`.
- **Grid Pointer (`Grid Pointer`)**: Symmetric `OK` long-press enter/exit; pure-Swift recursive quadtree (`6` levels of `2×2`, `1/4096` precision, `3+2+1` vector-arrow combo previews), 5 click modes (left / right / double-click / move-only / smooth 2-stage drag), and multi-display switching — fully decoupled from external tools.
- **Virtual Keyboard (`Virtual Keyboard`)**: Tap `TV` to open, hold `TV` to cycle dock edges (`Bottom → Top → Left → Right`, remembered persistently); compact `.statusBar` panel never steals focus or obscures IME candidate popups. Ships with 5 uniform 10×5 orthographic pages (Input, Nav/Edit, Symbols + 7 auto-centering pair macros, native macOS `Keypad`, and `F1–F20` + native macOS system controls), live CN/EN punctuation rendering, stackable left/right 3-state modifiers (with `Back/Home/Vol+/Vol-` holds toggling Left `⌥/⌘/⇧/⌃`), and `Menu` hold IME switch.
- **D-Pad Tool Palette (`Tool Palette`)**: Double-tap `TV` for a centered categorized action card panel (4 default groups — `System / Window / Apps / Audio & IME`, 27 curated actions) with wrapping D-Pad navigation, `Vol±` paging, per-card auto-dismiss or stay-open hold-repeat, `Home` keep-open batch runs, and `Menu` display switching.
- **Native `⌘Tab` App Switcher (`App Switcher`)**: Hold `TV` to keep macOS's native `⌘Tab` bar open with repeat navigation, `OK` confirm, `Home` hide (`⌘H`), `Back` cancel, and guaranteed `Esc + release ⌘` cleanup.

### 3. Multi-Source Voice & Optional RC003 Wireless Mic (`KeymoteMic.driver` · MIT)
- **Seamless source switching**: Pick between **Follow System (active default mic)**, **Remote Mic (`RC003`)**, or any physical microphone. Defaults to **scoped default input switching with guaranteed restore**, keeping calls and meetings untouched (plus an optional virtual-mic-only mode).
- **Works with your existing dictation tool**: Out-of-the-box support for macOS Dictation, WeType, Wispr Flow, Typeless, etc., including custom left/right modifier-only voice chords.
- **BLE ATVV wireless mic & battery**: Native `CoreBluetooth` ATVV v1.0 pipeline (16 kHz headerless IMA-ADPCM decoder, 50%–400% gain, pre-roll & drain, HTT-only + 60s countdown guard) and Battery Service (`2A19` / `2BED`), paired with a clean-room MIT CoreAudio HAL driver (`Drivers/KeymoteMic/`, `Keymote Remote Mic`).

### 4. Native CrAnE GUI Settings, Categorized Icon Library & Bilingual UI
- **3-group expandable sidebar (7 entries)**: **Mapping & Tools** (expandable Layers & Keys, expandable Tools covering all 4 tool editors, App Rules), **Input & Voice** (Feel & Timing, Voice), and **General & Config** (General & Appearance, Config & Security). Promotes to Dock & `⌘Tab` while open, returns to menu-bar background on `⌘W`, and quits only on `⌘Q`.
- **Full visual customization**: Interactive paper-surface `RC003` stage with hardware key-pick protection, live 1KRO latency hints, left/right & pure-modifier peak-latch shortcut recorder, Grid Pointer live preview canvas, Virtual Keyboard keycap matrix, and Tool Palette card designer with live overlay preview.
- **Centralized 4-tier icon system & custom Layer/Tool identity**: Brand + 13 canonical `rc003-*.svg` icons, zero-collision navigation chrome, built-in layer/tool defaults, and a shared 6-category × 12-symbol monochrome SF Symbol picker (`KeymoteIconCatalog`). Rename and re-icon any Layer or Tool with live updates across Settings, Overview, HUD pill, menu bar, and overlays.
- **Live i18n**: Instant switching between `System Default / 简体中文 / English` (with strict English fallback), stored in `UserDefaults` so changing UI language never pollutes `config.jsonc`.

### 5. 100% External Declarative JSONC Config & Hot-Reload
- Stored at `~/.config/keymote/config.jsonc` (`KEYMOTE_CONFIG` override), parsed with zero external dependencies (**JSONC** comments + trailing commas) alongside an auto-synced **`keymote.schema.json`** for editor & AI Agent autocomplete.
- Defaults to `extends: "builtin:default"` incremental patching + shared `templates` (or `extends: "none"` for full takeover). GUI edits auto-save after 280ms via minimal diff writeback (`ProfilePatchEncoder`) with 50-step Undo/Redo and automatic `.bak` backup before overwriting hand-commented or syntax-broken files.
- Parent-directory watcher with 200ms debounce & SHA256 deduplication (atomic-save safe), Last-Known-Good rollback on errors, fail-closed `runCommand` security switch, and headless `--validate-config [path] [--json]` / `--print-schema` CLI.

---

## Installation & Quick Start

- **OS**: macOS 14.0+ (Apple Silicon / `arm64`)
- **Hardware**: Xiaomi Bluetooth Remote 2 Pro (`RC003`, paired via macOS Bluetooth settings)

### Homebrew (Recommended)

```bash
brew tap xhugoliu/tap
brew trust xhugoliu/tap
brew install --cask --no-quarantine xhugoliu/tap/keymote
```

This installs `/Applications/Keymote.app` and symlinks the `keymote` CLI to `/opt/homebrew/bin/keymote` (`keymote --validate-config`, `keymote --print-schema`, `keymote --version`). Upgrade later with `brew upgrade --cask keymote`.

### GitHub Releases (DMG / ZIP)

Download `Keymote-v*-arm64.dmg` (or `.zip`) from [GitHub Releases](https://github.com/xhugoliu/keymote/releases/latest), drag `Keymote.app` into `/Applications`, and remove Gatekeeper quarantine once for ad-hoc builds:

```bash
xattr -dr com.apple.quarantine /Applications/Keymote.app
```

### Optional: RC003 Wireless Microphone Driver (`KeymoteMic.driver`, MIT)

To use `RC003`'s built-in ATVV wireless microphone, run the pre-built installer bundled inside `Keymote.app` (no compiler or source checkout required; also copyable from Settings → Voice):

```bash
/Applications/Keymote.app/Contents/Resources/Drivers/install-mic-driver.sh
# Uninstall: /Applications/Keymote.app/Contents/Resources/Drivers/uninstall-mic-driver.sh
```

### Build from Source (Apple Command Line Tools only — no full Xcode required)

```bash
# 1. One-time: create a local self-signed Code Signing cert ("Keymote Local Dev") to preserve TCC permissions
./scripts/setup-codesign.sh

# 2. Run all 102 unit tests, build release + bundled driver, sign, install to /Applications/Keymote.app, and launch
./scripts/build-app.sh --install --launch

# Run unit tests only (79 KeymoteCoreTests + 23 KeymoteMacTests)
swift test --enable-swift-testing --disable-xctest

# Regenerate all 12 bilingual showcase WebP images & animations (requires `brew install webp`)
./scripts/generate-showcase.sh
```

> **First-Launch Permissions**: Click the menu bar remote icon to grant **Input Monitoring** and **Accessibility** to `/Applications/Keymote.app`, then restart once. Grant **Bluetooth** when selecting Remote Mic to enable ATVV audio and battery readout. Rebuilds signed with the same local certificate keep permissions intact.

### In-App Updates

**Settings → General & Appearance** includes a native zero-dependency updater powered by GitHub Releases `latest.json` (honors macOS system proxy, retries once on transient network errors, verifies SHA256 + code signature + `--self-test`, and performs an atomic swap + relaunch). Ad-hoc signed updates may prompt you to re-toggle Input Monitoring or Accessibility in System Settings.

---

## Verified Hardware Boundaries

| Aspect | Verified Behavior | Design Choice |
| --- | --- | --- |
| **Host Approach** | Zero disassembly, zero firmware flashing (native macOS host engine) | Keeps stock low-power BLE behavior with zero hardware risk |
| **Key Concurrency** | All 13 keys readable; stock firmware (`FW 2671`) is **strictly `1KRO`** ([report](docs/experiments/2026-12-21-hid-matrix-report.md)) | Uses modal layers, single-key gestures, one-shot prefixes & interactive tools instead of physical combos |
| **USB-C Port** | Bottom USB-C is **charge-only** (no USB data enumeration) | 100% BLE HID + GATT |
| **Voice Stream** | ATVV v1.0 16 kHz IMA-ADPCM, hold-to-talk only, ~60s hardware cap | Enforces HTT + 60s countdown on Remote Mic; use System/physical mic for unlimited dictation |

---

## Documentation

### Active Specifications
- [Architecture & Data-Model Spec](docs/v1-architecture-spec.md) — SwiftPM boundaries, unified 4-category `Action` taxonomy vs tool controls, 4-tier routing, default keymap, and evolution boundaries.
- [External Declarative Config & Hot-Reload Spec](docs/config-spec.md) — `config.jsonc` flat DSL, preset merging & diff writeback, JSON Schema, hot-reload rollback, CLI, and command security gate.
- [Voice Microphone Source & ATVV Spec](docs/voice-mic-spec.md) — Multi-source scoped switching, `CoreBluetooth` ATVV / battery pipeline, and clean-room MIT `KeymoteMic.driver` HAL design.
- [Architecture & Interaction Ideas](docs/architecture-and-ideas.md) — Path trade-offs, eyes-free usage profiles, 1KRO state machine, and roadmap.

### Hardware Recon & Companion Tools
- [Hardware & Protocol Dossier](docs/hardware-dossier.md) — Device fingerprint, SoC, 86-byte HID descriptor, 9 GATT services, and ATVV limits.
- [HID Matrix Test Report](docs/experiments/2026-12-21-hid-matrix-report.md) — 13/13 single-key & 0/22 concurrency probe archive; companion probe `./Tools/HIDProbe/build.sh`.
- References & notes: [Brainstorm Vault](docs/brainstorm-ideas.md) · [Community References](docs/community-references.md) · [Chronological Notes](docs/notes/2026-12-21-hardware-recon.md) · [Agent & Contributor Guide](AGENTS.md).

## Roadmap

- **macOS Maintenance (`v1.0.0`)**: All Phase 1–2 capabilities, CI/CD pipelines, and Homebrew Cask distribution are complete; future updates focus on ergonomics, reliability, and backward-compatible config evolution.
- **Cross-Platform & Multi-Device (Contributions Welcome)**: `KeymoteCore` stays pure `Foundation` with zero platform coupling and `primary` logical modifiers reserved. Since active development is macOS-only for now, Windows / Linux host backends and additional `DeviceProfile` hardware adapters are not actively developed here — community Issues and PRs are warmly welcome.

## License

[MIT](./LICENSE)
