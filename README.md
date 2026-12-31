<a id="zh"></a>

<p align="center">
  <img src="Sources/KeymoteApp/Resources/Icons/keymote-app-icon.svg" width="96" height="96" alt="Keymote" />
</p>

<h1 align="center">Keymote</h1>

<p align="center"><a href="#en">English</a></p>

把 **小米蓝牙遥控器 2 Pro (`RC003`)** 改造成面向 macOS 的单手无线输入设备（支持冬天揣口袋盲操）：围绕 **13 键 1KRO 独立层状态机**、**Clickey 风格全屏总览与内置网格指针工具**、**内置无焦点正交虚拟键盘**、**120 Hz 平滑光标与触控板级滚轮**、以及 **多麦源选择与 RC003 BLE ATVV 无线麦（MIT 虚拟声卡驱动）**。

> 当前阶段：**v0.15.0 Phase 1–2 全部落地：桌面控制（默认 3 层 `窗口 / 标签 / 影音` + 主流浏览器/影音应用一次性自动切层 + 可配置 5 方位 HUD 胶囊）、四大内置交互工具（网格指针 / 虚拟键盘 / D-Pad 快捷工具盘 / 原生 `⌘Tab` 应用切换）、多麦源 / 遥控器无线麦（ATVV + MIT `KeymoteMic.driver`）、全量外部声明式 JSONC 配置热重载、原生 CrAnE 极简 GUI 分组可展开侧栏设置窗口（支持总览按 `菜单` 键直达对应层/工具、统一 6 分类 SF Symbol 图标库与全层/全工具自定义名称与图标）与全量中英双语国际化（系统默认 / 简体中文 / 英文，兜底英文并支持实时热切换）均已完备（SwiftPM 三模块 + 102 项 Swift Testing 单测，可安装至 `/Applications/Keymote.app` 直接日常使用；当前处于 1.0.0 前快速迭代期，允许破坏性变更，不保留历史配置兼容）**。

## 已实现能力

- **原生 CrAnE 极简 GUI 设置窗口（即时防抖自动保存 + 最小增量 Diff 写回）**：
  - 点击菜单栏 **「设置」**（或 `⌘,`）打开，开窗期间自动进入 Dock 与 `⌘Tab` 应用切换栏，`⌘W` 关闭窗口静默回落菜单栏后台运行，仅 `⌘Q` 退出；内置基于设计令牌的自定义极简悬浮滚动条、全套黑白纸墨控件与统一的 13 颗封装 `rc003-*.svg` 物理键图标；
  - **三组可展开树状侧栏（7 大入口）**：
    - **映射与工具**：可折叠展开的 **「按键与层」**（侧栏直列所有循环层 / 按需层与快速新建，右侧单行顶栏 + 自适应纸面可点击 `RC003` 展台 + 按遥控器直选防误触 + 3 手势检查器与实时 1KRO 延迟诊断 + 支持左右区分与纯修饰键峰值录制的双轨快捷键录制器 + 序列宏/外部命令编辑器）、可折叠展开的 **「工具」**（侧栏直达四大内置工具：**网格指针**实时点击缩放预览画布 + 4 套一键拓扑预设 + 单/双阶段分级网格与 `previewGroups` 组合分组 + 点击动作循环排序 + 显示/控制键/回退键；**虚拟键盘**横向多页增删排序与动态行列缩放 + 交互式键帽矩阵支持中英/Shift 实时预览、单格复制粘贴与完整 4 分类动作/控制检查器 + 4 方位停靠示意/初始光标/时序/物理键与长按修饰键；**工具盘**分组与动作卡片可视化管理 + 一键预览真实悬浮工具盘 + 任意 4 分类动作/App/外部命令编辑 + 记忆选择与控制键；**应用切换**图例与回退穿透键）、**「应用规则」**（从运行中应用或 `.app` 直接选入并解析图标与 Bundle ID）；
    - **输入与语音**：**「手感与时序」**（全局长按/双击/自动收起时序滑块 + 光标/滚轮加速曲线实时图示）、**「语音」**（统一入口管理运行态麦源/路由/增益/蓝牙驱动 + 一键全层语音热键向导 + 静态会话时序）；
    - **系统与配置**：**「通用与外观」**（**实时界面语言切换 `系统默认 / 简体中文 / English`（非简体中文一律兜底英文、无需重启、独立存 `UserDefaults` 不污染 `config.jsonc`）** + 5 方位胶囊屏幕示意点选实时预览）、**「配置与安全」**（外部命令审计总开关 + 实时语义诊断 + 增量 JSON 预览）；
  - **无损增量写回与并发护栏**：编辑后 280ms 防抖自动保存并支持 50 步撤销/重做（`⌘Z` / `⇧⌘Z`），通过 `ProfilePatchEncoder` 仅将相对 `builtin:default` 的差异写回 `config.jsonc`（无损透传手写虚拟键盘单格补丁与网格拓扑），写盘后同步更新监听签名杜绝自重载回环；首次覆盖含手写注释/模板或语法错误文件前先提示并自动生成 `config.jsonc.bak` 备份。

- **全量外部声明式配置与热重载（`~/.config/keymote/config.jsonc`）**：
  - 零三方依赖 **JSONC**（支持注释与尾逗号）+ 自动导出伴生 **`keymote.schema.json`**（VS Code / Cursor / Zed 与 AI Agent 开箱补全与校验），支持 `KEYMOTE_CONFIG` 环境变量覆盖及 `--validate-config [path] [--json]` / `--print-schema` 无头 CLI；
  - 默认 `extends: "builtin:default"` 增量覆盖与声明式 `templates` 共享模板（也支持 `extends: "none"` 从零接管），100% 覆盖自定义层、按需 App 自动层（`appRules`）、状态胶囊停靠位置（`hud.pillPosition`：`top/bottom/left/right/center`，默认底部）、全局 `timing` / 光标与滚轮速度曲线、语音热键与时序、**网格指针 `levels` 拓扑**及**虚拟键盘 `pages` / `pageOrder` 单格补丁与整页矩阵**（动态适配面板尺寸）；
  - 父目录级监听 + 200ms 防抖 + SHA256 去重（免疫编辑器原子保存换 inode），解析/语义报错自动保持上一有效版本（Last-Known-Good）并在菜单栏与 HUD 提示；热重载绝不覆盖 `UserDefaults` 运行态麦源选择；`runCommand` 外部命令默认受菜单栏总开关拦截保护并采用非阻塞并发执行；菜单栏超过 3 层自动切为紧凑下拉选择器并支持一键复制当前前台 App Bundle ID。

- **零拆机原厂直连 + 原生键屏蔽**：基于 macOS `IOHIDDevice + IOHIDManager` 双路去重读取 13 颗原始按键，启动时通过 `hidutil` 仅对 `RC003` 屏蔽原生系统键，退出自动恢复。
- **多麦源选择与遥控器无线麦 (`KeymoteMic.driver` · MIT)**：
  - 支持在 **`跟随系统（当前默认麦）`**、**`遥控器麦`** 及任意物理输入设备间自由切换；默认采用 **会话级临时切麦与自动恢复**（平时不占用系统默认麦，不影响会议/通话，并支持切回「仅驱动虚拟麦」模式）；自动过滤 `AVAudioEngine` 内部生成的 `AutoAggregate` 私有聚合设备；
  - `语音` 键跨层与工具内全局一致：**短按开关语音**（默认双击 `fn`，适配 macOS 原生听写与微信输入法等主流默认免提，200ms 消歧窗）、**双击盲切麦源**（单物理默认麦时自动去重为 `跟随系统 ↔ 遥控器麦` 二选一秒切）、**长按按住说话**（默认按住 `fn`，适配微信输入法 / Wispr Flow / Typeless 等默认按住说话，0 额外延迟）；个人自定义语音热键可在 `config.jsonc` 一处覆写；
  - 接入 `CoreBluetooth` Google **ATVV v1.0**（16 kHz 无帧头 IMA-ADPCM 解码、尖峰抑制与 3-tap 低通、50%–400% 增益调节、`pre-roll` 预缓存 + `drain` 排空、HTT-only 与 60s 倒计时保护）及 `180F` 电池电量/充电状态（`2A19` / `2BED`），配套 100% clean-room MIT CoreAudio HAL 虚拟麦驱动 `Drivers/KeymoteMic/`（`Keymote Remote Mic`，传输类型声明为 `USB`）。
- **独立层 1KRO 引擎 (`KeymoteCore`)**：
  - 术语清晰收敛为 **层 (`Layer`)**、**动作 (`Action`：`EngineAction` / `InputAction` / `OSAction` / `MacroAction` 四分类，物理层与虚拟键盘共用同一套执行器)**、**工具 (`Tool`，内部控制隔离为独立私有类型)** 与 **总览 (`Overview`)**；各层完全独立不穿透，单键支持 `tap` / `doubleTap` / `hold(.trigger | .repeat | .continuous)` 与按需零延迟消歧；
  - 完整支持区分左右的**纯修饰键组合**与连按触发（`voiceToggle:<chord>[*2]`，内置默认 `fn` 双击开关 + 按住说话，同时可在个人配置中无损绑定左右三修饰键等自定义热键），蓝牙断连/休眠自动释放防卡键、恢复系统默认麦并关闭活跃工具，且 **总览 / 网格指针 / 虚拟键盘统一支持 30 秒无操作自动退出**（任意按键自动续期）。
- **统一全屏总览与内置交互工具**：
  - **全屏总览 (`Overview`)**：长按 `电源键` 打开并全量接管 13 键，一屏统一查阅全部 **层**（默认内置 `窗口 / 标签 / 影音` 三层）与 **工具**（`网格指针 / 虚拟键盘 / 工具盘 / 应用切换`）的 SayAll 展开三手势图（中置 `RC003` + 贝塞尔引线）；支持 `←/→`（或 `音±`）切换、`↑/↓` 在层与工具间快跳、`OK` 直接切层或启动工具、`菜单` 直达设置窗口对应层/工具编辑页、`返回/电源` 关闭不漏键；
  - **内置原生 `⌘Tab` 交互应用切换 (`ToolID.appSwitcher`)**：全层长按 `TV` 键（≥ 220ms）随时唤出并保持 macOS 原生 `⌘Tab` 图标栏（配底部极简提示条），支持 `←/→/↑/↓/音±/菜单` 连续选应用、`OK` 确认切入、`返回` 取消、`主页` 隐藏选中应用（`⌘H`），断连/超时/电源切层自动发 `Esc` 并释放 `⌘` 绝不卡键；
  - **内置网格指针工具 (`ToolID.gridPointer`)**：`OK` 长按对称进/退，采用 **6 级 `2×2` 四叉树（`1/4096` 精度）+ `3+2+1` 矢量方向箭头组合预览**（`8×8` 三箭头 → `4×4` 两箭头 → `2×2` 单箭头），内置 5 态点击动作（左/右/双击/仅移动/两段式平滑拖拽）与多屏切换；
  - **内置 D-Pad 快捷工具盘 (`ToolID.toolPalette`)**：全层双击 `TV` 键（200ms 消歧窗）或总览内直启；非激活居中卡片式悬浮面板（默认收录 `系统 / 窗口 / 常用应用 / 音画与输入` 4 组共 27 张高频低记忆动作卡片），支持十字盘网格导航与行内环绕、`Vol±` 切组、`OK` 执行（可按卡片配置执行后自动关闭或保持打开并支持按住连发如音量/亮度/空间切换）、`主页` 强制保持打开连续触发、`菜单` 切屏，并支持在 `config.jsonc` 与 GUI 设置窗口中自由增删分组、收录常用 App / 窗口列命令（如 `filmwmctl`） / 系统控制 / 序列宏；
  - **内置无焦点虚拟键盘 (`ToolID.virtualKeyboard`)**：全层 `TV` 单击打开，工具内短按 `TV` 退出、长按 `TV` 下→上→左→右循环移位并持久化记忆停靠位置（默认底部），`.statusBar` 紧凑悬浮面板（不抢焦点、不遮挡中文输入法候选窗）；提供 **5 页 10×5 正交布局**（支持留白格自动跳过与中英文条件标点渲染：`输入`含顶排数字 `1–0` 与微软双拼 `;`、`导航`含定制编辑导航与全选/复制/粘贴/剪切/撤销/搜索、`符号`含单符与 7 颗成对自动置中宏并随输入法动态切换 `[]↔【】` 等中文标点、`数字`含纯正 macOS `Keypad` 18 键、`系统`左 5×4 `F1–F20` + 右 5×4 原生调用调度中心/显示桌面/应用窗口/锁屏/强退/截屏及音量媒体）、`p31n` 对称左右可叠加三态修饰键栏（且 4 颗左修饰键直接映射至 `返回/主页/音+/音-` 长按）、十字盘长按半行跳/纵跳顶底，以及物理键短按退格/空格/回车与 `菜单` 长按切中英。
- **开箱 3 层预设（`窗口 → 标签 → 影音`）**：
  - **`窗口` 层（底座）**：120 Hz 平滑光标、`Menu` `Cmd+Tab` / `Cmd+Shift+Tab` / 长按 `Cmd+Space` 聚焦搜索、`Back` 同应用切窗（`Cmd+\``）/ 启动台 / 长按 `Cmd+Q`（420ms 防误退）、`Home` `Esc` / `Cmd+H` / 调度中心、`Vol±` 空间切换（`Ctrl+←/→`）/ 显示桌面 / 应用窗口 / 平滑滚屏；
  - **`标签` 层**：`Back` `Cmd+Shift+[` / `Cmd+Shift+]` 切标签 / 长按 `Cmd+W` 关标签、`Home` `Cmd+[` / `Cmd+]` 后退前进 / 长按 `Cmd+F` 页内查找、`Menu` `Cmd+R` 刷新 / `Cmd+T` 新建标签 / 长按 `Cmd+L` 地址栏、`Vol±` `PgUp/PgDn` / `Home/End` 与平滑滚屏；
  - **`影音` 层**：0ms 系统音量与快退快进连发、`Space` 播停、`F` 全屏、`Esc` 退全屏、`M`/`C`/系统静音、评论区滚屏与全局媒体控制；三层统一保持 `Power` 松手即切、`Voice`、`网格指针`、`虚拟键盘` 与 `应用切换` 全局一致；
  - **零心智负担应用自动切层**：无“手动锁定 / 自动”双模式概念，切入主流浏览器（Safari / Chrome / Arc / Dia / Edge / Firefox / Brave / Vivaldi / Opera / Orion / Zen / Comet）自动进入 `标签` 层，切入主流影音应用（Apple Music / Apple TV / Podcasts / QuickTime / Spotify / IINA / VLC / Infuse / mpv / 网易云音乐 / QQ 音乐 / 哔哩哔哩）自动进入 `影音` 层，切入未命中规则的应用维持原选中层；停留在当前应用内随时可按 `Power` 自由切层，下次切走再进入命中应用会再次触发（遥控器未连接时静默跟层不弹 HUD 打扰；可在 `config.jsonc` 中通过 `appRulesMode: "prepend"` 追加个人规则或 `"appRules": []` 关闭）。

## 快速构建与安装（仅需 Command Line Tools）

```sh
# 1. 首次运行：在登录钥匙串生成本地自签证书（"Keymote Local Dev"），避免重编掉权限
./scripts/setup-codesign.sh

# 2. 运行 99 项单测、release 编译、签名并安装拉起 /Applications/Keymote.app
./scripts/build-app.sh --install --launch

# 3. （可选）编译并安装 MIT 虚拟麦驱动 KeymoteMic.driver，以启用 RC003 遥控器内置麦克风
./scripts/install-mic-driver.sh
# 如需卸载虚拟麦驱动：./scripts/uninstall-mic-driver.sh

# 仅跑核心与 macOS 单元测试
swift test --enable-swift-testing --disable-xctest
```

> 首次启动后点击菜单栏遥控器图标，按引导为 `/Applications/Keymote.app` 授予「输入监控」和「辅助功能」权限并重启一次即可；如需使用遥控器内置麦克风，在菜单栏选择「遥控器麦」时授予「蓝牙」权限。后续用同一证书重装不再掉权限。

## 架构与硬件边界

- **技术路线**：采用 **路线 A（零拆机 / 零刷机，macOS 原生宿主端引擎）**，前期仅适配 macOS；暂不考虑硬件 Dongle（路线 B）和拆机刷固件（路线 C）。
- **已验证硬件边界**：13 键全部原生可读但固件为 **严格 `1KRO`**（见 [实测报告](docs/experiments/2026-12-21-hid-matrix-report.md)），底部 Type-C 为 **纯充电口**。

## 文档索引

- [v1 架构与数据结构规范](docs/v1-architecture-spec.md) — SwiftPM 模块边界与全景架构图、统一 `Action` 四分类与工具控制解耦、4 级路由与一次性应用切层、默认键位表，以及开放用户配置与多端（macOS / Windows / Linux）演进边界。
- [语音麦克风源与 ATVV 架构规范](docs/voice-mic-spec.md) — 多麦源选择与会话级临时切麦恢复、`CoreBluetooth` ATVV 16 kHz IMA-ADPCM + `2A19`/`2BED` 电量管线、HTT/60s 守护与 clean-room MIT `KeymoteMic.driver` HAL 驱动设计。
- [外部声明式配置与热重载规范](docs/config-spec.md) — `~/.config/keymote/config.jsonc` 扁平 DSL、预设增量覆盖与共享模板、自动生成 JSON Schema、父目录热重载回滚与外部命令安全边界。
- [硬件与协议探底档案](docs/hardware-dossier.md) — 设备指纹、主控芯片证据链、外设盘点、86 字节 HID Report Descriptor 拆解、9 个 GATT 服务全景、ATVV 限制与实测清单。
- [架构路线与交互构想](docs/architecture-and-ideas.md) — 路线取舍、真实使用画像、13 键 1KRO 状态机与分阶段演进路线。
- [脑暴灵感池](docs/brainstorm-ideas.md) — 跨项目借鉴（`Touckey` / `Clickey` / `FilmWM` / `P31n` / `KeyPulse`）与口袋盲操发散点子汇总。
- [社区项目巡礼与创意拆解](docs/community-references.md) — 除 `SayAll` 外 10+ 款 `RC003` 开源项目的交互与工程思路摘录。
- 讨论与里程碑纪要：[2026-12-21 硬件摸底与立项](docs/notes/2026-12-21-hardware-recon.md) · [2026-12-23 v1 工程落地与网格指针](docs/notes/2026-12-23-v1-mvp-and-grid-pointer.md) · [2026-12-25 虚拟键盘与总览升级](docs/notes/2026-12-25-virtual-keyboard-tool.md)。
- [智能体与开发指南](AGENTS.md) — 当前阶段边界、文档事实层级、不可妥协约束与代码地图。

## 附带工具：可视化 HID 并发与鬼影探针

用于实测并追溯 `RC003` 的 13 键边沿、多键并发能力与鬼影边界（结论已归档于 [2026-12-21-hid-matrix-report.md](docs/experiments/2026-12-21-hid-matrix-report.md)）：

```sh
./Tools/HIDProbe/build.sh
open "dist/Keymote HID Probe.app"
```

## 下一步

1. **Phase 2（已完成）**：无焦点 D-Pad 虚拟键盘、D-Pad 快捷工具盘（`ToolID.toolPalette`）、多麦源选择与 `RC003` BLE ATVV 无线麦 / 电量显示、全量外部声明式 JSONC 配置热重载与 CLI 校验、全量中英双语国际化，以及原生 GUI 分组可展开全量设置窗口均已落地。
2. **Phase 3（长期）**：跨平台多端演进（Windows / Linux 宿主适配、`primary` 逻辑主修饰键、`AppMatcher` 与 `DeviceProfile` 多设备扩展）。

## 许可证

[MIT](./LICENSE)

---

<a id="en"></a>

# Keymote

<p align="center"><a href="#zh">简体中文</a></p>

Turn a **Xiaomi Bluetooth Remote 2 Pro (`RC003`)** into a ZMK-inspired one-handed wireless controller for macOS (designed for eyes-free pocket operation): built around a **13-key 1KRO independent-layer state machine**, **Clickey-style full-screen Overview & built-in Grid Pointer tool**, a **non-activating orthographic Virtual Keyboard**, **120 Hz smooth pointer & trackpad-phase scrolling**, and **multi-source voice input with optional RC003 BLE ATVV wireless mic (MIT HAL driver)**.

> Current phase: **v0.15.0 Phase 1–2 complete: desktop engine (default 3 layers `Window / Tab / Media` + zero-mode one-shot auto-switching for mainstream browsers & media apps + 5-position configurable HUD pill), 4 built-in interactive tools (Grid Pointer, Virtual Keyboard, D-Pad Tool Palette, and native `⌘Tab` App Switcher), multi-source voice / RC003 BLE ATVV wireless mic (clean-room MIT `KeymoteMic.driver`), 100%-complete external declarative JSONC config hot-reload, native CrAnE minimalist grouped expandable-sidebar GUI Settings window (with Overview `Menu` deep-linking, centralized 6-category SF Symbol catalog, and user-customizable names & icons for all Layers and Tools), and full i18n (`System Default / 简体中文 / English` with strict English fallback & live switching) are live (3-target SwiftPM architecture + 102 Swift Testing unit tests, installable to `/Applications/Keymote.app` for daily use; pre-1.0.0 rapid iteration — breaking changes are allowed without legacy config compatibility)**.

## What's Live

- **Native CrAnE minimalist GUI Settings window (instant debounced auto-save + minimal incremental diff writeback)**:
  - Open from the menu bar **Settings** button (or `⌘,`); promotes to Dock & `⌘Tab` App Switcher while open, returns silently to menu-bar background on `⌘W`, and quits only on `⌘Q`; crafted with unified CrAnE monochrome controls, custom token-driven floating scrollbar, and canonical 13 `rc003-*.svg` physical key icons;
  - **3-group expandable tree sidebar (7 entries)**:
    - **Mapping & Tools**: expandable **Layers & Keys** (cycle & on-demand layers directly in the sidebar + quick add, single-row header + adaptive paper-surface interactive `RC003` stage + live hardware key-pick protection + 3-gesture inspector with live 1KRO latency hints + left/right & pure-modifier peak-latch shortcut recorder + macro/command editors), expandable **Tools** (direct sidebar access to all 4 built-in tools: **Grid Pointer** interactive solid-triangle crop preview canvas, 4 topology presets, single/combo level & stage cell mapping, `previewGroups` chips, click action cycle, display/control/fallback keys; **Virtual Keyboard** multi-page CRUD & dynamic grid sizing, interactive keycap matrix with live CN/EN & Shift preview, copy/paste cells & full 4-category action/control inspector, 4-edge dock map, initial cursor, timings, physical keys & hold modifiers; **Tool Palette** categorized action card groups, live floating overlay preview button, full 4-category action/app/command card editor & key settings; **App Switcher** legend & pass-through fallback keys), and **App Rules** (pick running apps or `.app` bundles with auto icons & bundle IDs);
    - **Input & Voice**: **Feel & Timing** (global hold/double-tap/auto-dismiss timing sliders + pointer/scroll acceleration curves with live graph) and **Voice** (runtime mic/routing/gain/BLE/driver status + one-click all-layer voice hotkey wizard + static session timing);
    - **System & Config**: **General & Appearance** (**live UI language switcher `System Default / 简体中文 / English` with strict English fallback, instant hot-refresh, and `UserDefaults` persistence outside `config.jsonc`** + 5-position visual HUD pill map with live preview) and **Config & Security** (`runCommand` audit switch, live `ProfileValidator` diagnostics, incremental JSON diff preview);
  - **Lossless incremental writeback & safety guards**: 280ms debounced auto-save with 50-step Undo/Redo (`⌘Z` / `⇧⌘Z`), writing minimal `builtin:default` diffs via `ProfilePatchEncoder` (losslessly preserving custom OSK cell patches and Grid Pointer levels), updating watcher SHA256 signatures to prevent reload echoes, and prompting + creating `config.jsonc.bak` before first overwrite of hand-commented, templated, or syntax-broken files.

- **Full external declarative JSONC config, hot-reload & CLI validation (`~/.config/keymote/config.jsonc`)**:
  - Zero-dependency **JSONC** (comments + trailing commas) with auto-exported companion **`keymote.schema.json`** for editor & AI Agent autocomplete/validation (`KEYMOTE_CONFIG` override + `--validate-config [path] [--json]` & `--print-schema` headless CLI);
  - Defaults to `extends: "builtin:default"` incremental patching + shared `templates` (or `extends: "none"` for full takeover), covering custom layers, on-demand App-Aware layers (`appRules`), HUD status pill placement (`hud.pillPosition`: `top/bottom/left/right/center`, default `bottom`), `timing`, pointer/scroll speed curves, voice hotkeys/timing, **Grid Pointer `levels`**, and **Virtual Keyboard `pages` / `pageOrder`** (per-cell coordinate patches or full 2D grids with dynamic panel sizing);
  - Parent-directory watcher with 200ms debounce & SHA256 deduplication (atomic-save safe), Last-Known-Good rollback with field-path diagnostics, strict separation from runtime `UserDefaults` mic source preferences, fail-closed `runCommand` authorization toggle + non-blocking execution, 3+ layer menu dropdown, and one-click frontmost App Bundle ID copy.

- **Zero-disassembly HID capture + native key shield**: Reads all 13 raw `RC003` keys via deduplicated `IOHIDDevice + IOHIDManager` callbacks while temporarily neutralizing macOS native actions via scoped `hidutil UserKeyMapping` (automatically restored on exit).
- **Multi-source voice mic & RC003 wireless mic (`KeymoteMic.driver` · MIT)**:
  - Switch seamlessly between **Follow System (showing active default mic)**, **Remote Mic (`RC003`)**, and any connected physical microphone; defaults to **scoped default input switching with guaranteed restore** so calls and meetings are never hijacked (plus an optional virtual-mic-only routing mode), while filtering out internal `AVAudioEngine` `AutoAggregate` devices;
  - Consistent global `Voice` bindings across all layers & tools: **short-tap toggle** (default double-tap `Fn` for stock macOS Dictation & WeType/Typeless hands-free toggle, 200ms disambiguation window), **double-tap cycle mic source** (auto-deduplicated into a 2-way `System ↔ Remote Mic` toggle when a single default physical mic is present), and **hold push-to-talk** (default hold `Fn` for WeType / Wispr Flow / Typeless PTT, zero extra latency) — easily overridden in `config.jsonc` for custom modifier-only chords;
  - Native `CoreBluetooth` Google **ATVV v1.0** pipeline (16 kHz headerless IMA-ADPCM decoder, spike suppression + 3-tap smoothing, 50%–400% gain, pre-roll & drain, HTT-only + 60s guard) and Battery Service (`2A19` / `2BED`) readout, paired with a clean-room MIT CoreAudio HAL plugin (`Drivers/KeymoteMic/`, `Keymote Remote Mic` reporting `USB` transport).
- **Independent-layer 1KRO engine (`KeymoteCore`)**:
  - Clean terminology separating **Layers (`Layer`)**, **Actions (`Action`: categorized into `EngineAction` / `InputAction` / `OSAction` / `MacroAction`, shared uniformly by layers and Virtual Keyboard cells)**, **Tools (`Tool`, with tool-private controls strictly isolated)**, and **Overview (`Overview`)**; layers are strictly independent with zero fallthrough, supporting `tap` / `doubleTap` / `hold(.trigger | .repeat | .continuous)` and lazy zero-penalty disambiguation;
  - Explicit left/right **modifier-only chords** (`KeyChord`) and multi-tap voice toggles (`voiceToggle:<chord>[*2]`) via `CGEvent` `flagsChanged` + device masks, with automatic anti-stuck-key cleanup + default input restore on disconnect/sleep and a unified **30-second idle auto-dismiss** across Overview, Grid Pointer, and Virtual Keyboard (refreshed on any remote key press).
- **Unified full-screen Overview & built-in interactive tools**:
  - **Full-screen Overview (`Overview`)**: Hold `Power` to open a full-takeover SayAll-inspired 13-key reference covering both **Layers** (`Window / Tab / Media`) and **Tools** (`Grid Pointer / Virtual Keyboard / Tool Palette / App Switcher`); browse with `←/→` (or `Vol±`), jump between layers & tools with `↑/↓`, press `OK` to switch layers or launch tools directly, `Menu` to jump straight to that layer or tool in Settings, and `Back`/`Power` to dismiss cleanly;
  - **Built-in native `⌘Tab` interactive App Switcher (`ToolID.appSwitcher`)**: Hold `TV` (≥ 220ms) from any layer to keep macOS's native `⌘Tab` bar open with `←/→/↑/↓/Vol±/Menu` repeat navigation, `OK` to commit, `Back` to cancel, `Home` to hide (`⌘H`), and guaranteed `Esc + release ⌘` cleanup on disconnect/timeout/layer switch;
  - **Built-in Grid Pointer tool (`ToolID.gridPointer`)**: Symmetric `OK` long-press enter/exit, **6-level `2×2` quadtree (`1/4096` precision) with `3+2+1` vector-arrow combo previews** (`8×8` → `4×4` → `2×2` | `4×4` → `2×2` | `2×2`), 5-mode click cycle (left / right / double-click / move-only / smooth 2-stage drag), and multi-monitor switching;
  - **Built-in D-Pad Tool Palette (`ToolID.toolPalette`)**: Double-tap `TV` (200ms window) from any layer or launch from Overview; non-activating floating categorized card palette (ships with 4 default groups — `System / Window / Apps / Audio & IME` — totaling 27 curated actions) supporting D-Pad wrapping grid navigation, `Vol±` group switching, `OK` run (auto-dismiss or stay-open with hold-repeat for volume/brightness/spaces), `Home` keep-open batch execution, `Menu` display switching, and full customization in `config.jsonc` & GUI Settings (favorite apps, tiling CLIs like `filmwmctl`, system controls, macros);
  - **Built-in non-activating Virtual Keyboard (`ToolID.virtualKeyboard`)**: `TV` tap to open from any layer, `TV` short-tap to dismiss / `TV` long-press to cycle screen-edge position (`Bottom → Top → Left → Right`, persistently remembered across sessions & restarts, default `Bottom`), compact `.statusBar` floating panel (never steals focus or obscures IME candidate popups); **5 uniform 10×5 orthographic pages** with smart-skip spacers and live Chinese/English conditional punctuation rendering (`Input` with top-row `digit1–0` & Shuangpin `;`, `Nav` with custom navigation/backtick/Return/dual-Space + Copy/Paste/Cut/Select All/Undo/Find, `Symbols` with single symbols + 7 auto-centering pair macros adapting `[]↔【】` etc. to the active IME, `Numpad` with all 18 native macOS `kVK_ANSI_Keypad*` keys, and `System` pairing Left 5×4 `F1–F20` with Right 5×4 native macOS Mission Control / Show Desktop / App Exposé / Lock / Force Quit / Screenshot & volume/media), `p31n`-mirrored stackable left/right 3-state modifiers (with `Back`/`Home`/`Vol+`/`Vol-` long-press toggling Left `⌥`/`⌘`/`⇧`/`⌃`), D-pad hold half-row/edge jumps, physical shortcuts for Backspace/Space/Return, and `Menu` long-press to toggle Chinese/English IME.
- **Out-of-the-box 3-layer preset (`Window → Tab → Media`)**:
  - **`Window` (base)**: 120 Hz smooth pointer gliding, `Menu` `Cmd+Tab` / `Cmd+Shift+Tab` / hold `Cmd+Space` Spotlight, `Back` same-app window cycling (`Cmd+\``) / Launchpad / hold `Cmd+Q` (420ms), `Home` `Esc` / `Cmd+H` / Mission Control, `Vol±` Spaces (`Ctrl+←/→`) / Show Desktop / App Exposé / smooth scrolling;
  - **`Tab`**: `Back` `Cmd+Shift+[` / `Cmd+Shift+]` tab cycling / hold `Cmd+W` close tab, `Home` `Cmd+[` / `Cmd+]` back/forward / hold `Cmd+F` find, `Menu` `Cmd+R` reload / `Cmd+T` new tab / hold `Cmd+L` address bar, `Vol±` `PgUp/PgDn` / `Home/End` & smooth scrolling;
  - **`Media`**: 0ms system volume & seek repeat, `Space` play/pause, `F` fullscreen, `Esc` exit fullscreen, `M`/`C`/system mute, global media transport, and comment-section scrolling — keeping `Power`, `Voice`, Grid Pointer, Virtual Keyboard, and App Switcher anchored across all 3 layers;
  - **Zero-mode one-shot app auto-switching**: No "manual lock vs. auto" mode toggle to manage — activating mainstream browsers (Safari, Chrome, Arc, Dia, Edge, Firefox, Brave, Vivaldi, Opera, Orion, Zen, Comet) enters `Tab`, activating mainstream media apps (Apple Music, Apple TV, Podcasts, QuickTime, Spotify, IINA, VLC, Infuse, mpv, NetEase Cloud Music, QQ Music, Bilibili) enters `Media`, and unmatched apps keep the currently selected layer. You can freely tap `Power` to switch layers at any time; re-entering a matched app triggers its rule again (silent when RC003 is disconnected; extend with `appRulesMode: "prepend"` or disable with `"appRules": []` in `config.jsonc`).

## Quick Build & Install (Command Line Tools Only)

```sh
# 1. One-time: create a local self-signed Code Signing cert ("Keymote Local Dev") to keep TCC permissions across rebuilds
./scripts/setup-codesign.sh

# 2. Run 99 unit tests, build release, sign, install to /Applications/Keymote.app, and launch
./scripts/build-app.sh --install --launch

# 3. Optional: build & install the clean-room MIT virtual mic driver to use RC003's built-in mic
./scripts/install-mic-driver.sh
# To uninstall the virtual mic driver: ./scripts/uninstall-mic-driver.sh

# Run unit tests only
swift test --enable-swift-testing --disable-xctest
```

> On first launch, click the menu bar remote icon to grant **Input Monitoring** and **Accessibility** to `/Applications/Keymote.app` and restart once. Grant **Bluetooth** when selecting Remote Mic to enable ATVV audio and battery readout. Subsequent rebuilds signed with the same local certificate preserve permissions.

## Scope & Verified Hardware Constraints

- **Technical approach**: **Path A (zero disassembly / zero reflashing, native macOS host engine)**, targeting macOS first; hardware dongles (Path B) and firmware reflashing (Path C) remain deferred.
- **Verified hardware limits**: All 13 keys are natively readable, stock firmware (`FW 2671`) is **strictly `1KRO`** (see [test report](docs/experiments/2026-12-21-hid-matrix-report.md)), and the bottom USB-C port is **charge-only**.

## Documentation Index

- [v1 Architecture & Data-Model Spec](docs/v1-architecture-spec.md) — SwiftPM module boundaries & architecture diagrams, unified 4-category `Action` taxonomy vs tool-private controls, 4-tier routing with one-shot app-entry triggers, default keymap, and evolution boundaries for open user config & multi-platform (macOS / Windows / Linux) support.
- [Voice Microphone Source & ATVV Spec](docs/voice-mic-spec.md) — Multi-source mic selection, scoped default input switching & restore, `CoreBluetooth` ATVV 16 kHz IMA-ADPCM + `2A19`/`2BED` battery pipeline, HTT/60s guards, and clean-room MIT `KeymoteMic.driver` HAL architecture.
- [External Declarative Config & Hot-Reload Spec](docs/config-spec.md) — `~/.config/keymote/config.jsonc` flat DSL, preset overrides & shared templates, auto-exported JSON Schema, atomic-save hot-reload with rollback, and external command security gate.
- [Hardware & Protocol Dossier](docs/hardware-dossier.md) — Device fingerprint, SoC evidence chain, peripheral inventory, 86-byte HID Report Descriptor breakdown, 9 GATT services, ATVV limits, and test checklist.
- [Architecture & Interaction Ideas](docs/architecture-and-ideas.md) — Path trade-offs, usage profiles, 13-key 1KRO state machine, and phased roadmap.
- [Brainstorm Vault](docs/brainstorm-ideas.md) — Cross-project takeaways (`Touckey` / `Clickey` / `FilmWM` / `P31n` / `KeyPulse`) and eyes-free pocket ideas.
- [Community References](docs/community-references.md) — Interaction and engineering highlights from 10+ open-source `RC003` projects beyond `SayAll`.
- Chronological notes: [2026-12-21 Hardware Recon](docs/notes/2026-12-21-hardware-recon.md) · [2026-12-23 v1 MVP & Grid Pointer](docs/notes/2026-12-23-v1-mvp-and-grid-pointer.md) · [2026-12-25 Virtual Keyboard & Overview](docs/notes/2026-12-25-virtual-keyboard-tool.md).
- [Agent & Contributor Guide](AGENTS.md) — Current phase gate, documentation truth hierarchy, frozen constraints, and code map.

## Companion Tool: Visual HID Concurrency & Ghosting Probe

Built to test and trace `RC003` 13-key edges, multi-key concurrency, and ghosting limits on real hardware (results archived in [2026-12-21-hid-matrix-report.md](docs/experiments/2026-12-21-hid-matrix-report.md)):

```sh
./Tools/HIDProbe/build.sh
open "dist/Keymote HID Probe.app"
```

## Next Steps

1. **Phase 2 (Complete)**: Non-activating D-Pad virtual keyboard, D-Pad Tool Palette (`ToolID.toolPalette`), multi-source mic routing, `RC003` BLE ATVV wireless mic / battery status, 100%-complete external declarative JSONC config hot-reload + CLI validator, full bilingual i18n, and the native grouped expandable-sidebar GUI Settings window are all live.
2. **Phase 3 (Long-Term)**: Multi-platform expansion (Windows / Linux host backends, logical `primary` modifier, `AppMatcher`, and `DeviceProfile` multi-device support).

## License

[MIT](./LICENSE)
