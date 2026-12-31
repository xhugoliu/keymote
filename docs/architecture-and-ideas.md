# 架构路线与交互构想

## 1. 路线决策

| 路线 | 形态 | 当前决策 | 理由与备忘 |
| --- | --- | --- | --- |
| **路线 A** | 零拆机，原生宿主引擎（当前先以 Swift `IOHIDManager` + `CoreBluetooth` 跑透 macOS，长期面向 macOS / Windows / Linux） | **✅ 选定（前期先攻 macOS 单端快迭代）** | 零硬件破坏、保留 1.2 µA 原厂省电、macOS 原生拿到全部 13 键原始 HID 报告（无 Windows `kbdhid` 吞键问题）、完全契合现有 Swift 工具链（`filmwm` / `p31n-insight`）；核心状态机 `KeymoteCore` 零平台依赖，待交互与配置协议定型后再向 Win/Linux 延展 |
| 路线 B | 硬件中间人 Dongle（nRF52840 / ESP32-S3 做 BLE Central → USB HID + UAC） | ⏸ 暂不考虑 | 跨平台免驱和可控连接参数有吸引力，但多带硬件且改不了原厂 60s HTT 限制；等路线 A 交互跑透后再评估 |
| 路线 C | 拆壳 J-Link SWD 给 `OM6623` 刷自制固件 | ⏸ 暂不考虑 | 调研已证实**不能直接刷 ZMK**（`onmicro/zephyr` 仅 2023 年旧上游 fork，无公开 OM662x BLE 移植；社区方案如 `zxcirr/freeink` 是 OnMicro BSD-3 C SDK + 闭源 BLE ROM 库 + GCC 12.3.1），且存在卡扣损壳、eFuse SWD 读保护、OM6623 vs OM6626 差异等高沉没成本 |

---

## 2. 真实使用画像与核心设计原则

`Keymote` 不是另一个面向大众的“无线麦伴侣”，而是针对 **单手盲操（甚至冬天把遥控器揣在口袋里操作）** 打磨的桌面微控制器。

### 2.1 高频真实场景
1. **窗口间切换**：在多个应用/窗口之间丝滑穿梭（原生 `Cmd+Tab` / 深度联动 [filmwm](https://github.com/xhugoliu/filmwm) 横向胶片流）。
2. **浏览文章 / 文档**：上下平滑滚动、翻页、切标签、少量精准点击。
3. **浏览对话（AI / 聊天）**：滚动对话流、切会话、按语音键回复、确认发送。
4. **冬天揣口袋盲操**：手不离开口袋、眼睛只看屏幕，依靠遥控器物理手感锚点（十字圆盘 + 右侧长条音量键）与屏幕视觉反馈完成闭环。

### 2.2 相对纯硬件 QMK/ZMK 的“降维优势”
纯硬件多图层键盘（如 31 键 9 层）最大的门槛在于硬件是“盲”的，记忆负担全压在人脑上。`Keymote` 作为 macOS 宿主端应用，拥有**屏幕画布与系统上下文视野**：
- **实时视觉层提示（`which-key` 风格无焦点 HUD）**：平时极简或静默；触发 `&osl`/Leader 前缀后若短暂停顿（如 >180 ms），屏幕浮现按 `RC003` 真实布局排布的迷你 13 键提示卡，彻底消除记忆负担；配置修改后 HUD 同步刷新。
- **随时唤出遥控器友好型屏幕工具**：低频动作不必塞进深层硬背，而是唤出专供 `↑↓←→ + OK + Back` 操作的无焦点微面板（工具盘、虚拟键盘、网格指针）。
- **App-Aware 自动切层**：根据前台应用自动挂载最顺手的默认层，未被覆盖的按键如 `&trans` 透传至全局层。
- **语音分工克制**：语音仍是主力文字输入，但**转写交给第三方语音输入法，`Keymote` 优先负责可靠的快捷键唤醒**（揣口袋配合耳机/音频眼镜/Mac 麦克风即可零驱动使用；ATVV 遥控器无线麦作为后续可选能力）。

---

## 3. 核心模块构想（macOS 路线 A）

### 3.1 输入采集层（Zero-Driver Raw HID + BLE）
- **HID 通道 (`IOHIDManager` / `IOHIDDevice`)**：
  - 匹配 `VID=0x2717, PID=0x32B8`，直接读取 Report ID `0x01` 原始报文，得到精确物理边沿（press/release + mach timestamp）。
  - macOS 27 上普通用户态无法独占（seize）键盘类 HID 设备；已实机验证采用 **`hidutil UserKeyMapping` 仅对 `RC003` 屏蔽原生系统键 + `IOHIDDeviceRegisterInputReportWithTimeStampCallback` 设备级回调** 可稳定接收全部 13 键且零系统误触（退出自动恢复）。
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

### 3.3 语音唤醒与多麦源策略（双模式统一抽象，详见 [voice-mic-spec.md](voice-mic-spec.md)）
- **定位**：不做自研 ASR，转文字交给用户已有的第三方语音输入法，遥控器既可作为物理唤醒器，也可作为可选无线麦源，并支持在系统多麦克风间按需切换。
- **模式 A（默认 · 系统/指定物理麦）**：语音键触发第三方语音输入法快捷键（短按开关语音 + 长按按住说话），支持「跟随系统默认」或指定任意物理麦克风（如耳机/音频眼镜/Mac 麦，会话级临时切换并自动恢复），零虚拟声卡依赖、无 60s 时长限制。
- **模式 B（内置扩展 · RC003 ATVV 无线麦）**：接入 `CoreBluetooth` `AB5E0001` 16 kHz IMA-ADPCM 音频流并经自研 MIT CoreAudio HAL 驱动（`Drivers/KeymoteMic/`，并兼容已装回环虚拟麦）灌入虚拟麦克风；结合会话级自动切麦（或仅驱动虚拟麦）、`pre-roll` / `drain` 首尾保护、强制 HTT 按住语义与 60s 会话提醒。

### 3.4 屏幕视觉减负与微工具（宿主端核心竞争力）
1. **无焦点 HUD（状态角标 + 全屏总览 `Overview` / 前缀提示）**：
   - 切层、触发前缀或按住持续动作时屏幕底边闪现轻量角标，平时完全静默隐藏；
   - 长按 `电源` 打开全屏接管 **总览 (`Overview`)**，可浏览全部「层」与「工具」的 13 键三手势说明并按 `OK` 直接切层或启动工具；进入 `&osl` / Leader 前缀犹豫超阈值时自动弹出非接管前缀提示；
   - 任何时候按 `Back` / `电源` 可一键退出总览回到安全态，且 **总览、网格指针、虚拟键盘统一内置 30 秒无操作自动退出**（遥控器任意按键自动续期，防口袋误触或放下遥控器后长期滞留）。
2. **D-Pad 虚拟键盘（OSK，`ToolID.virtualKeyboard`，✅ 已落地）**：
   - 专为极少数“语音不好打”的字符（双拼拼音、数字、符号、导航/系统音量亮度截图、任意组合快捷键）设计；
   - 默认层 `TV` 键 0ms 对称进/退；以 `.statusBar` 层级非激活紧凑悬浮窗呈现（不抢焦点、不遮挡中文输入法候选词窗，支持底部 ↔ 顶部停靠）；
   - 采用 5 页 10×5 统一正交布局（支持留白格自动跳过与中英文标点条件渲染：`输入`含顶排数字 `1–0` 与微软双拼 `;`、`导航`含定制编辑导航含 `` ` ``/回车/双空格与复制/粘贴/剪切/全选/搜索、`符号`含单符与 7 颗成对自动置中宏且随输入法动态切换 `[]↔【】` 等中文标点、`数字`含纯正 macOS `Keypad` 18 键、`系统`左 5×4 放 `F1–F20`、右 5×4 原生调用调度中心/显示桌面/应用窗口/锁屏/强退/截屏及音量媒体），支持 `↑↓←→` 长按半行跳/纵跳顶底、`Vol±` 短按切页、物理 `返回`/`主页`/`菜单` 短按直出退格/空格/回车、`菜单` 长按切中英、`TV` 长按四向移位；
   - **左右独立修饰键（`左/右 ⌥⌘⇧⌃` + `fn`，对齐 `p31n` 对称序）采用「关 → 单次粘滞 → 锁定 → 关」三态可叠加模式**，跨页保留并在敲完主键后自动释放粘滞态，且 **4 颗左修饰键直接绑定至 `返回 / 主页 / 音+ / 音-` 长按**（盲操一键切左修饰），完美适配 1KRO 单手输入任意复杂快捷键。
3. **D-Pad 快捷工具盘（`ToolID.toolPalette`，✅ 已落地）**：
   - 非激活居中分组卡片面板（默认内置 `系统 / 窗口 / 常用应用 / 音画与输入` 4 组），支持 `↑↓←→` 网格导航与列记忆、`Vol±` 切组、`OK` 按卡片配置自动关闭或保持打开连发、`主页` 强制保持打开连续触发、`菜单` 切屏；可在 `config.jsonc` 与 GUI 设置窗口中自由定制常用 App、窗口列命令（如 `filmwmctl`）、系统控制与序列宏。

### 3.5 指针控制：内置网格指针工具（✅ 已落地）

- **架构拍板**：**不联动外部 `Clickey.app`**，已在 `Keymote` 内原生移植纯 Swift 递归网格指针引擎 [GridPointerEngine.swift](../Sources/KeymoteCore/Tools/GridPointerEngine.swift)（参考 [xhugoliu/clickey](https://github.com/xhugoliu/clickey) 的纯函数 `Region` 裁剪算法）。
  - 优点：零跨进程耦合、不干扰主力键盘的 `Clickey` 配置、天然免疫 macOS Secure Input 全局热键拦截，且全流程 100% 匹配 `RC003` 的 `1KRO` 特性。
- **当前已实现拓扑**（详见 [v1-architecture-spec.md](v1-architecture-spec.md)）：
  - 以 **工具 (`ToolID.gridPointer`)** 形态接入，**`OK` 长按（≥ 240ms）对称进入/退出**，大拇指全程不离十字盘；
  - 采用 **6 级 `2×2` 四叉树（`↑ / → / ← / ↓` 矢量箭头，`1/4096` 精度）+ `3+2+1` 分组组合预览**（`8×8` → `4×4` → `2×2` | `4×4` → `2×2` | `2×2`），只需 3 眼即可直达任意小按钮；
  - 内置 5 态点击动作循环（左键 / 右键 / 双击 / 仅移动 / 两段式拖拽）与多屏切换，并支持 `single` / `combo` 双模式随时切换拓扑。

---

## 4. 分阶段开发路线

1. **Phase 1 — 口袋盲操 MVP + 内置网格指针（✅ v1 已落地）**：
   - `RC003` HID 采集（macOS 27.3 `IOHIDDevice + IOHIDManager` 双路去重 + `hidutil` 原生键屏蔽与退出自动恢复）；
   - 独立层 1KRO 状态机（`Base` + `App-Aware` + `Locked Layer` + `Transient` + `Overview` + `Tool` 接管），`Codable` 纯值模型（v1 先以 Swift DSL 硬编码 `DefaultKeymap` 快迭代）；
   - 核心场景动作：120 Hz 平滑光标与带 `CGScrollPhase`（防 Mos 劫持、对齐 `p31n` 曲线）的平滑滚屏、支持左右纯修饰键的微信输入法双态语音唤醒、网页浏览/调度中心快捷键；
   - Clickey 风格全屏 **总览 (`Overview`)**（长按电源全量接管浏览全部层与工具并支持 `OK` 切层/直启工具）+ 内置 `3+2+1` 6 级矢量箭头网格指针工具；
   - 本机固定自签证书 + `/Applications/Keymote.app` 一键测试安装脚本。
2. **Phase 2 — 虚拟键盘、快捷工具盘、遥控器无线麦与开放用户配置（✅ 已全部落地）**：
   - ✅ 内置无焦点 D-Pad 虚拟键盘（`ToolID.virtualKeyboard`，5 页 10×5 正交布局含留白跳空 + 中英文条件标点渲染 + 顶排标准数字 `1–0` + 成对自动置中符号宏 + 独立 `Keypad` 小键盘 + 常用编辑快捷 + `F1–F20` 与原生 macOS 系统合并页 + `p31n` 风格左右可叠加粘滞/锁定修饰键 + `返/主/音±` 长按快切左修饰 + `菜单` 长按 Carbon 中英切换；与物理层彻底共用统一 `Action` 四分类抽象 `EngineAction / InputAction / OSAction / MacroAction`，工具内部控制隔离于 `VirtualKeyboardControl`）；
   - ✅ 多麦源选择与 `RC003` BLE ATVV 无线麦（`CoreAudio` 麦源枚举与会话级临时切麦恢复、`语音` 键双击盲切、自动过滤 `AutoAggregate` 私有设备、`CoreBluetooth` ATVV 16 kHz IMA-ADPCM 与 `2A19`/`2BED` 电量采集、MIT 洁净自研 `KeymoteMic.driver` CoreAudio HAL 驱动，真机验证通过）；
   - ✅ 开放全量外部声明式配置热重载（详见 [config-spec.md](config-spec.md)：顶层 `KeymoteProfile`、零三方依赖 JSONC 扁平 DSL、`builtin:default` 增量覆盖与 `templates`、虚拟键盘 `pages`/`pageOrder` 逐格与整页定制、网格指针 `levels` 拓扑定制、自动导出 `keymote.schema.json`、`--validate-config` CLI、父目录原子保存热重载 + Last-Known-Good 回滚、静动分离与 `runCommand` 安全总开关、3+ 层菜单栏下拉与 App-Aware Bundle ID 辅助复制）；
   - ✅ 原生 CrAnE 极简 GUI 设置窗口（6 大核心页：按键与层 / 应用规则 / **工具（网格指针实时裁剪预览、拓扑预设、单/双阶段层级网格、组合分组、点击动作循环、显示与控制键；虚拟键盘多页管理、交互矩阵支持中英/Shift 预览与全量单元格检查器、4 方位停靠、初始光标、时序与物理键/长按修饰；应用切换回退键）** / 手势与外观 / 语音 / 配置与安全；280ms 防抖自动保存 + 50 步撤销重做 + `ProfilePatchEncoder` 最小增量 Diff 写回与手写注释/模板自动 `.bak` 备份；自适应纸面交互式 `RC003` 画布与物理键防误触拾取；左右纯修饰键录制器；自定义令牌悬浮滚动条；开窗进入 Dock 与 `⌘Tab`、`⌘W` 仅关窗回落菜单栏、`⌘Q` 退出）；
   - ✅ 全量中英双语国际化（i18n，支持 `系统默认 / 简体中文 / English` 实时热切换与严格英文兜底，零依赖纯 Swift `L10n` + JSON 词典 + `{en,zh-Hans}.lproj/InfoPlist.strings`，内置数据模型与界面语言彻底解耦、切换语言不污染 `config.jsonc`）；
   - ✅ D-Pad 快捷工具盘（`ToolID.toolPalette`，4 组默认动作卡片含系统/窗口/常用 App/音画输入，支持保持打开连发、总览一键直启、全量 JSONC 配置/Schema/Diff 写回与 GUI 可视化分组卡片编辑及一键预览悬浮盘）。
3. **Phase 3 — 多端延展（macOS / Windows / Linux）**：
   - 待单端交互与 `KeymoteProfile` 配置协议稳定后，按 [v1-architecture-spec.md 第 9 节](v1-architecture-spec.md#9-长期演进边界开放用户配置与多端macos--windows--linux预留) 推进跨平台抽象（`primary` 逻辑主修饰键、`AppMatcher`、`DeviceProfile`、Win/Linux HID 与输入后端）。
