# Keymote 语音麦克风源与多源选择架构规范

> 状态：**活跃设计规范（2026-12-31 同步，`v0.15.0`）**，作为 Keymote 接入 `RC003` BLE ATVV 遥控器麦克风、MIT 虚拟麦克风驱动与 macOS 多麦源选择/会话级路由的唯一技术规范。  
> 硬件协议真值严格遵循 [hardware-dossier.md](hardware-dossier.md)（`AB5E0001` ATVV v1.0、16 kHz 无帧头 IMA-ADPCM 120B/帧、HTT-only、~60s 原厂会话上限、`180F` `2A19`/`2BED` 电量与充电状态）。

---

## 1. 目标与边界

1. **双场景无缝切换**：
   - **佩戴耳机 / 音频眼镜 / 坐桌前**：走系统默认麦或指定物理麦（如 `Mijia Audio Glasses 2`），保留零延迟、无 60s 上限、支持短按开关 + 长按说话双态的既有体验；
   - **手持遥控器 / 离机远距离**：一键切换至 **遥控器麦克风（`RC003` BLE ATVV）**，通过虚拟麦克风喂给微信输入法、macOS 听写、Typeless、Vokie 等任意第三方语音工具。
2. **绝不污染日常系统通话**：
   - 默认采用 **会话级临时切麦 + 自动恢复（Scoped Default Input Switch）**；平时不占用系统默认麦克风，会议/微信通话/录音零受影响；
   - 同时保留 **仅驱动虚拟麦（Virtual Mic Only）** 路由模式，供已在工具内部锁定虚拟麦的高级用户使用。
3. **保持 MIT 许可纯净与零强依赖**：
   - 自研轻量纯 C CoreAudio `AudioServerPlugIn` 驱动 `Drivers/KeymoteMic/`（MIT 许可，不引入 GPL 代码）；
   - 未安装 `KeymoteMic.driver` 时，不阻止多物理麦源选择与 BLE 电量/采集能力；如本机已存在兼容的回环虚拟麦（例如 `BlackHole 2ch` 或 `MiRemoteV 2ch`），亦支持自动识别为兼容输出目标，安装 `KeymoteMic.driver` 后自动优先使用 `Keymote Remote Mic`。
4. **蓝牙权限克制**：
   - 仅在已获蓝牙授权或用户显式选择遥控器麦 / 点击授权时初始化 `CBCentralManager`；无头 `--self-test` 与纯系统麦用户不弹无关权限框。

---

## 2. 模块落点与数据流

```mermaid
flowchart LR
  subgraph Remote["RC003 硬件双通道"]
    HID["HID Report 0x01
语音键边沿 (0x003E)"]
    BLE["BLE GATT
ATVV AB5E0001 (120B ADPCM)
Battery 180F (2A19 / 2BED)"]
  end

  subgraph Core["KeymoteCore (纯 Foundation · 零平台依赖)"]
    ATVV["ATVVProtocol
GET_CAPS · IMAADPCMDecoder · PCM 后处理"]
    Model["VoiceMicSource / VoiceMicRoutingMode
OSAction (.voiceToggle / .cycleVoiceMicSource)
ContinuousAction (.voicePushToTalk)"]
    Engine["KeymoteEngine
语音键状态机输出"]
  end

  subgraph Mac["KeymoteMac (macOS 音频与 BLE 管线)"]
    BLESrc["RC003BLEAudioSource
CoreBluetooth 独立 bleQueue"]
    AudioMgr["AudioInputDeviceManager
CoreAudio 枚举 · 热插拔 · 临时切换与恢复"]
    VOut["VirtualMicOutput
AVAudioEngine 16kHz -> 虚拟麦 · pre-roll / drain"]
    Coord["VoiceSessionCoordinator
协调源解析 · HTT 约束 · 时序同步 · 60s 守护"]
  end

  subgraph HAL["CoreAudio HAL (MIT 可选驱动)"]
    Driver["KeymoteMic.driver
UID: com.xhugoliu.keymote.mic
Transport: USB (规避虚拟声卡过滤)"]
  end

  subgraph App["KeymoteApp (菜单栏与 HUD)"]
    Popover["StatusBarController
语音麦源选择 · 路由模式 · BLE 电量 · 驱动状态"]
    HUD["HUDWindowController
切源轻角标 · 遥控器麦提示与 60s 倒计时"]
  end

  HID --> Engine --> Coord
  BLE --> BLESrc --> ATVV --> Coord
  Coord --> AudioMgr
  Coord --> VOut --> Driver
  Coord --> Popover
  Coord --> HUD
```

| Target / 目录 | 新增/变更组件 | 职责 |
| --- | --- | --- |
| `KeymoteCore` | `Model/VoiceSource.swift`、`Protocol/ATVVProtocol.swift`、`Model/Action.swift`、`Model/DefaultKeymap.swift` | 麦源模型、路由策略、BLE 电量/音频快照、ATVV 协议编解码与 IMA-ADPCM 纯值解码器、语义化语音动作（`.voiceToggle` / `.voicePushToTalk` / `.cycleVoiceMicSource`） |
| `KeymoteMac` | `Audio/AudioInputDeviceManager.swift`、`Audio/VirtualMicOutput.swift`、`Audio/RC003BLEAudioSource.swift`、`Audio/VoiceSessionCoordinator.swift`、`KeymoteRuntime.swift`、`Permissions.swift` | CoreAudio 输入设备管理与会话级默认输入切换恢复、CoreBluetooth ATVV 语音/电量采集、`AVAudioEngine` 回环输出与排空、语音会话总控与蓝牙权限检测 |
| `KeymoteApp` | `StatusBarController.swift`、`HUDWindowController.swift`、`AppViewModel.swift`、`KeymoteApp.swift` | 菜单栏麦源选择/路由切换/电量显示、HUD 切源与遥控器麦状态/提示角标、无头自检扩展 |
| `Drivers/KeymoteMic` | `KeymoteMicDriver.c`、`Info.plist` + `scripts/{build,install,uninstall}-mic-driver.sh` | Clean-room MIT CoreAudio HAL 虚拟麦克风插件（`Keymote Remote Mic`，UID `com.xhugoliu.keymote.mic`，`TransportType = USB`） |

---

## 3. 核心数据结构（`KeymoteCore`）

### 3.1 语音麦源与路由模式

```swift
public enum VoiceMicSource: Codable, Equatable, Hashable, Sendable {
    /// 跟随 macOS 当前默认输入设备（零侵入，不切换系统输入）。
    case systemDefault
    /// 使用 RC003 遥控器内置麦克风（BLE ATVV -> 虚拟麦克风）。
    case remoteMic
    /// 指定某一具体 CoreAudio 输入设备（按稳定 UID 持久化）。
    case audioDevice(uid: String, name: String)
}

public enum VoiceMicRoutingMode: String, Codable, CaseIterable, Hashable, Sendable {
    /// 会话级临时切换系统默认输入并在结束/异常后自动恢复（推荐，适配微信输入法/系统听写）。
    case scopedDefaultSwitch
    /// 仅向虚拟麦灌入音频，绝不修改 macOS 系统默认输入（适配 App 内独立选麦的语音工具）。
    case virtualMicOnly
}
```

- **内部聚合设备过滤**：枚举物理输入设备时自动忽略 `kAudioDeviceTransportTypeAutoAggregate`（`'fgrp'`）及 `CADefaultDeviceAggregate-*` 等 `AVAudioEngine` 进程私有聚合设备，并在启动加载配置时对历史误存的此类 UID 自动兜底回退至 `.systemDefault`。
- **展示口径**：菜单栏选择器与 HUD 提示统一以 `跟随系统（当前默认麦）` 呈现 `.systemDefault`，直观反映实际收音设备。
- **静动配置边界**：运行态高频切换的 `selectedSource`、`routingMode` 与 `remoteMicGainPercent` 持久化于 `UserDefaults`，外部配置文件（`config.jsonc`）热重载仅通过 `applyTimingConfig(_:)` 更新静态时序与回退策略（`VoiceTimingConfig`），绝不覆盖当前已选麦源。

### 3.2 语义化语音动作

为将语音输入与普通快捷键彻底解耦，并支持用户任意自定义语音快捷键（含连按触发与左右区分的纯修饰键热键）：
- `OSAction.voiceToggle(KeyChord, tapCount: Int = 1)`：点按开关语音（内置默认 `双击 fn` / `voiceToggle:fn*2`，适配 macOS 原生听写与微信输入法等默认免提快捷键；个人自定义热键如 `左⌃左⇧左⌘` 可在 `config.jsonc` 覆写）；
- `OSAction.cycleVoiceMicSource`：在可用麦源间循环切换（可绑定至物理键或虚拟键盘，切换后弹 HUD 角标）；
- `OSAction.setVoiceMicSource(VoiceMicSource)`：直切至指定麦源；
- `ContinuousAction.voicePushToTalk(KeyChord)`：按住说话持续态（内置默认 `按住 fn` / `voicePTT:fn`，适配微信输入法 / Wispr Flow / Typeless 等主流默认按住说话）。

---

## 4. 按键语义与时序对齐规则

| 维度 | 解析结果为「系统 / 指定物理麦」 | 解析结果为「遥控器麦 (ATVV)」 |
| --- | --- | --- |
| **短按 `Voice`（`.voiceToggle`）** | 经 200ms 双击消歧窗后触发；若选特定物理麦且为 `scopedDefaultSwitch`：奇数次短按临时切入目标麦并标记 toggle 会话，偶数次短按发结束键并在提交窗后恢复原默认麦；选 `systemDefault` 时直接发键 | **不发开关热键**（因 RC003 原厂固件不支持主动 `MIC_OPEN`，松手即无音频），丢弃短暂 pre-roll 并在 HUD 轻提示 `遥控器麦请按住说话` |
| **双击 `Voice`（`.cycleVoiceMicSource`）** | 200ms 窗口内第二下 `keyDown` 0ms 立即循环切麦源；若本机仅有 1 颗物理麦且即当前系统默认麦，自动去重为 `跟随系统 ↔ 遥控器麦` 二选一秒切 | 同左（直接切走，不误弹“请按住说话”提示），底部 HUD 立刻闪现新麦源 |
| **长按 `Voice`（`.voicePushToTalk`）** | 开始：按需切麦 → 按下 PTT 组合键；松手：释放组合键 → 延迟提交窗（默认 `250 ms`）恢复原默认麦 | `keyDown` / `AUDIO_START` 立即缓冲 `pre-roll`（上限 1.5s）→ 达长按阈值切麦、冲刷 `pre-roll` 并按下 PTT 组合键 → 实时灌入后续 PCM → 松手后 `drain` 排空队列再释放 PTT 组合键 → 提交窗后恢复原默认麦 |
| **不可用自动回退** | 若指定物理麦已拔出/断开，且开启自动回退：回退至当前系统默认麦并提示 | 若 BLE 未连或无可用虚拟麦驱动，且开启自动回退：回退至当前系统默认麦并提示（此时允许短按开关） |
| **60 秒原厂断流保护** | 无上限 | 录音期间在 HUD 显示实时时长/剩余提醒；若按住期间收到远端提前 `STREAM_STOP`，立即排空、释放 PTT 热键、恢复原默认麦并提示 `遥控器麦已达 60s 上限` |
| **安全清理闭环** | 蓝牙断连、系统休眠、`resetAll`、App 退出时，一律强制结束 toggle/PTT 会话并恢复 `previousDefaultInputUID` | 同左，并立即清空 `VirtualMicOutput` 与 `pre-roll` 缓冲防止残音/爆音 |

---

## 5. ATVV 协议与 PCM 处理细节

- **GATT 服务与特征**：
  - ATVV Service `AB5E0001-5A21-4F05-BC7D-AF01F617B664`：
    - Transmit (`AB5E0002`, write)：发送 `GET_CAPS` v1.0（`0A 01 00 00 03 03`）确认 16 kHz 与帧长（`120` 字节 = `240` samples = `15 ms`）；
    - Audio (`AB5E0003`, notify)：连续接收无帧头 4-bit IMA/DVI ADPCM 帧；
    - Control (`AB5E0004`, notify)：处理 `AUDIO_START (0x04)`、`AUDIO_STOP (0x00)`、`AUDIO_SYNC (0x0A)`、`CAPS_RESP (0x0B)`。
  - Battery Service `0x180F`：读取/订阅 `2A19`（电量百分比）与 `2BED`（BAS v1.1 外部电源/充电状态）。
- **ADPCM 解码与后处理**：
  - 高半字节优先（high-nibble-first），`predictor` 与 `stepIndex` 跨帧连续保持，仅在会话开始或收到 `AUDIO_SYNC` 时重置；
  - 解码输出 16-bit PCM 后执行单点尖峰抑制 + `[0.25, 0.5, 0.25]` 3-tap 低通平滑，最终转为 Float32 并应用输出增益（默认 `100%`，可配置 `50%–400%`）与 `[-1, 1]` 硬限幅。

---

## 6. 自研 MIT 虚拟麦克风驱动（`Drivers/KeymoteMic`）

- **许可**：100% clean-room C 实现（仅引用 macOS 公开 SDK `<CoreAudio/AudioServerPlugIn.h>`），归属本仓库 MIT 许可。
- **设备参数**：
  - Bundle ID：`com.xhugoliu.keymote.driver.mic`
  - Device UID：`com.xhugoliu.keymote.mic`
  - 显示名称：`Keymote Remote Mic`
  - 传输类型：`kAudioDeviceTransportTypeUSB`（规避拒绝 `Virtual` 声卡的第三方输入法）
  - 采样率：`16000 / 44100 / 48000 Hz`（默认 `48000 Hz`，2ch Float32，`AVAudioEngine` 自动将 16 kHz 单声道上采样并复制至双声道）
  - 环形缓冲：16384 帧无锁回环缓冲，带原子写边界追踪，无输出写入时 `ReadInput` 严格输出静音 `0.0f`，避免陈旧缓冲回放。
- **兼容性优先顺序（`VirtualMicOutput`）**：
  1. 优先绑定 `com.xhugoliu.keymote.mic`（`Keymote Remote Mic`）；
  2. 若尚未安装上述驱动，可选兼容本机已有的回环虚拟麦（如 `BlackHole2ch_UID` / `MiRemoteV2ch_UID`），并在菜单栏标注当前绑定的虚拟麦通道及提供安装 Keymote 原生驱动指引。
