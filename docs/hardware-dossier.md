# 小米蓝牙遥控器 2 Pro (`RC003`) 硬件与协议探底档案

本文档汇总 2026-12-21 对 **小米蓝牙遥控器 2 Pro (`RC003`)** 的硬件与协议调研结果，严格区分：

- **实机实测**：直接从已配对 macOS 设备（`system_profiler` / `ioreg`）读取的公开协议字段（个人设备标识已脱敏）；
- **社区实录 / 拆解证据**：来自开源项目实机抓包（`HD838A/remote-mic-app`、`GetSayAll/remote-mic-app-windows`、`QL-4/RemoteMapper`、`leowzz/axonkey`）与姊妹机 `RC001-MS` 拆解；
- **待实机验证**：尚未在真机上闭合的硬件边界项。

---

## 1. 实机硬件指纹（已脱敏）

| 项目 | 实测值 | 说明 |
| --- | --- | --- |
| 蓝牙名称 | `小米蓝牙语音遥控器` | 广播名另可能出现 `MI RC` / `Xiaomi Bluetooth Remote 2 Pro` |
| 蓝牙 MAC 前缀 | `C0:5D:39:XX:XX:XX` | OUI `C0:5D:39` 归属 **江苏汇通集团（Jiangsu Huitong Group）**，ODM 代工厂（后三字节已脱敏） |
| VID / PID | `0x2717` (10007) / `0x32B8` (12984) | `VendorIDSource = 1`，小米蓝牙遥控器 2 (`RC001`) 与 2 Pro (`RC003`) 共用 |
| HID Version | `0x00A4` (164) | PnP ID `2A50`: `01 17 27 B8 32 A4 00` |
| Manufacturer (`2A29`) | `MIOM` | **MI**（小米）+ **OM**（**昂瑞微 OnMicro**） |
| Model Number (`2A24`) | `RC003` | 唯一可靠区分 `RC003`（充电款 2 Pro）与 `RC001`（7 号电池款 2 代）的字段 |
| Hardware Revision (`2A27`) | `V2.0` | IORegistry `kBTHardwareRevisionKey` |
| Firmware Revision (`2A26`) | `2671` | IORegistry `kBTFirmwareRevisionKey` |
| Software Revision (`2A28`) | `A.7.0.6` | 来自同版 `RC003` GATT dump（`41 2E 37 2E 30 2E 36`） |
| Serial Number (`2A25`) | `250519` | 与社区多台 `RC003` 样本同值，推测为固件/批次日期 `2025-05-19`，非单机唯一序列号 |
| Report Interval | `8000` µs (125 Hz) | macOS IORegistry `ReportInterval` |
| GAP PPCP (`2A04`) | `10 00 10 00 31 00 58 02` | 期望间隔 20 ms（min=max=16×1.25ms），**`slave_latency = 49`**，监督超时 6000 ms（Windows HCI 实测亦见 12.5 ms / latency=49 / timeout=5000 ms） |

> 注：高 `slave_latency = 49` 带来极低待机功耗，但也意味着空闲唤醒存在链路延迟，且在部分 Windows Realtek 蓝牙适配器上出现过约 46 s 周期的 LL Response Timeout (`0x22`) 断连案例。

---

## 2. 主控芯片与板级硬件

### 2.1 主控 SoC：昂瑞微 OnMicro `OM6623` / `OM662x` 平台

不拆机即可通过四条独立证据交叉锁定主控厂商与架构：

1. DIS `2A29` 厂商名为 **`MIOM`**；
2. GATT 暴露了 **`0x01BF`** 厂商服务 —— `0x01BF` 是 Bluetooth SIG 分配给 **Hongkong OnMicro Electronics Limited（昂瑞微）** 的官方 Company ID；
3. GATT 暴露了 **`0xFE59`** OTA/DFU 服务，特征组合为 `8EC90001` / `8EC90002` + `00000003`（读取值为 `"Version1.0"`）+ `0000FF02` / `0000FF03`，与 OnMicro `onmicro_dfu`（借用 Nordic DFU UUID 壳并附加扩展特征）高度一致；
4. 共用完全相同固件基线（`MIOM` / `V2.0` / `2671` / `2717:32B8` / 相同 HID 描述符与 GATT 拓扑）的姊妹机 `RC001-MS`，在 EET-China 实机拆解中主控丝印为 **`OM6623UM`**。

**OM6623 / OM6626 同代芯片典型规格：**

- **CPU**：ARM Cortex-M4，最高主频 64 MHz
- **存储**：典型 80 KB SRAM + 1 MB Serial Flash（XIP），8 KB I-Cache，256-bit eFuse
- **无线**：BLE 5.3/5.4 + 2.4 GHz 私有协议，发射功率最高 +8 dBm，深度休眠电流约 1.2 µA
- **外设**：最多约 25 GPIO、8 通道 DMA、12-bit GPADC / Audio ADC、UART/SPI/I2C、硬件 AES-128/256、TRNG
- **调试/烧录接口**：标准 SWD (`SWCLK` / `SWDIO`)、UART ISP (`TXD` / `RXD` + `BOOT`)；姊妹机 `RC001-MS` 主板丝印实拍引出了上述焊盘以及 32 MHz 晶振、PCB 天线 `ANT1`

*证据边界*：`RC003` 本体的高清 PCB 拆解图公开较少，其主控具体后缀是否同样为 `OM6623UM`、PCB 焊盘是否保留以及 eFuse 读保护状态尚未物理实证（当前走路线 A，不依赖拆机）。

### 2.2 外围硬件盘点

| 硬件能力 | 状态 | 细节与可用性 |
| --- | --- | --- |
| 13 颗实体微动/锅仔片按键 | ✅ 有 | 全部经 HOGP HID Report ID `0x01` 上报，macOS 可直读原始字节 |
| 内置麦克风 + Audio ADC | ✅ 有 | 经 ATVV GATT 输出 16 kHz 单声道无帧头 IMA-ADPCM |
| 300 mAh 锂电 + Type-C 充电 | ✅ 有 | 除 `2A19` 电量百分比外，独有 BAS v1.1 **`2BED` (Battery Level Status)**，可感知外部供电与充放电状态 |
| 顶部红外发射管（IR LED） | ✅ 有 | 原厂仅用于电视未连蓝牙/深睡开关机等基础红外场景；路线 A 下无法由 Mac 侧任意触发 |
| NFC（一碰投屏） | ⚠️ 无源贴纸 | 面板内侧独立无源 NFC 标签 + 防磁片，**与主控 MCU 无电路连接**；待手机实测芯片型号与是否可改写 |
| Type-C USB 数据 | ❌ 实测无 | 2026-12-21 使用带数据脚的 Type-C 线实测（充电灯亮）：`ioreg -p IOUSB`、`system_profiler SPUSBDataType`、`/dev/cu.*` 均无任何 USB/串口/有线 HID 枚举，确认为纯供电充电口（与 OM6623/OM6626 无 USB 控制器一致） |
| 陀螺仪 / IMU | ❌ 无 | 无空鼠/体感硬件 |
| 按键背光 | ❌ 无 | 纯盲按 |
| 蜂鸣器 | ❌ 无 | 无硬件发声找回 |

---

## 3. 物理按键布局与 HID Usage 映射

依据 `RC003` 实机面板几何（坐标参考 `axonkey` 的 `rc003.svg` 描述符）与实测 HID Usage（全部位于 Usage Page `0x07` Keyboard/Keypad）：

```text
  顶部双键:      [ Power ]              [ Voice ]

  拇指五向区:               [   Up   ]
                 [ Left ]   [   OK   ]   [ Right ]
                            [  Down  ]

  下排 3×2 区:   [ Back  ]              [ Vol + ]  ┐ 音量一体
                 [ Home  ]              [ Vol - ]  ┘ 翘板键
                 [ Menu  ]              [  TV   ]
```

| 物理按键 | HID Usage (`Page 0x07`) | 标准键盘含义 | macOS / 跨平台注意点 |
| --- | --- | --- | --- |
| Power（电源） | `0x0066` | Keyboard Power | 需注意避免触发系统电源/睡眠原生事件 |
| Voice（语音） | `0x003E` | F5 | 按住同时走 HID `0x3E` + BLE ATVV 语音流；部分场景会泄漏系统 F5 |
| Up（上） | `0x0052` | Up Arrow | 标准方向键 |
| Down（下） | `0x0051` | Down Arrow | 标准方向键 |
| Left（左） | `0x0050` | Left Arrow | 标准方向键 |
| Right（右） | `0x004F` | Right Arrow | 标准方向键 |
| OK（确认） | `0x0028` | Return (Enter) | 标准回车键 |
| Back（返回） | `0x00F1` | 非标准保留码 | Windows `kbdhid` 会丢弃；**macOS `IOHIDManager` 原生可见** |
| Home（主页） | `0x004A` | Home | 与 Menu 长按组合触发蓝牙配对 |
| Menu（菜单） | `0x0065` | Application / Menu | 与 Home 长按组合触发蓝牙配对 |
| TV（电视） | `0x0035` | Grave Accent (`~`) | macOS 上对应原生按键事件需在独占/抑制层处理 |
| Vol +（音量加） | `0x0080` | Volume Up (Page 07) | Windows `kbdhid` 会丢弃；**macOS `IOHIDManager` 原生可见**，同时触发系统音量事件 |
| Vol −（音量减） | `0x0081` | Volume Down (Page 07) | 同上 |

---

## 4. HID Report Descriptor 完整解析

从 `ioreg -r -c IOHIDDevice` 提取的 86 字节原始描述符：

```hex
05010906a10105070906a101850195037510150025fe190029fe8100c00600ff0900a101850675089578150025ff190029ff8100850775089578150025ff190029ff8100850875089578150025ff190029ff8100c0c0
```

解码结构：

```text
Usage Page (Generic Desktop 0x01)
Usage (Keyboard 0x06)
Collection (Application)
  Usage Page (Keyboard/Keypad 0x07)
  Usage (0x06)
  Collection (Application)
    Report ID (0x01)
    Report Count (3)
    Report Size (16)              ; 3 × 16-bit 小端数组 = 6 字节，协议层支持 3KRO
    Logical Min (0x00) .. Max (0xFE)
    Usage Min (0x00) .. Max (0xFE)
    Input (Data, Array, Abs)
  End Collection

  Usage Page (Vendor Defined 0xFF00)
  Usage (0x00)
  Collection (Application)
    Report ID (0x06): 120 × 8-bit Input Array  ; 120 字节，用途待确认（疑似旧版 MiTV HID 语音通道残留）
    Report ID (0x07): 120 × 8-bit Input Array  ; 同上
    Report ID (0x08): 120 × 8-bit Input Array  ; 同上
  End Collection
End Collection
```

**关键观察与实测结论（2026-12-21 实机已验证）**：
- 虽然 Report ID `0x01` 在描述符层面声明了 **3 个并发键槽（3KRO）**，但通过 `Keymote HID Probe` 实测（详见 [2026-12-21 实测报告](experiments/2026-12-21-hid-matrix-report.md)，累计 132 帧原始报文）：
  - **13 颗单键全部稳定通过 Down / Up 成对边沿体检**（含 `Back 0x00F1`、`Vol+ 0x0080`、`Vol- 0x0081`、`Power 0x0066`、`Voice 0x003E`、`TV 0x0035`），无未知 Usage，无黏连；
  - **实测最高并发键数 = `1KRO`**：22 组跨区/同区代表性双键（十字盘内、下排 3×2、跨区组合、顶部键组合）**0 对出现同帧并发**，说明 `FW 2671` 在硬件扫描或固件上报层为严格 1KRO（仅原厂内部拦截 `Home + Menu` 作蓝牙配对）；因此三键与矩阵鬼影无继续测试必要；
  - **Report ID `0x06` / `0x07` / `0x08`**：全程 0 次触发。
- `MaxInputReportSize = 121`（1 字节 Report ID + 120 字节 payload），`MaxOutputReportSize = 1`，`MaxFeatureReportSize = 1`。

---

## 5. BLE GATT 服务全景（9 个服务）

综合社区实机 `gatt-probe-enum.log` 与 `remote-mic-app` 源码验证：

| Service UUID | 名称 / 用途 | 关键 Characteristics | 已知行为与备注 |
| --- | --- | --- | --- |
| `0x1800` | Generic Access | `2A00` 名称、`2A01` Appearance (`0x03C1` Keyboard)、`2A04` PPCP、`2AA6` | 只读 |
| `0x1801` | Generic Attribute | `2A05` Service Changed (indicate) | 标准 |
| `0x180A` | Device Information | `2A29` `MIOM`、`2A24` `RC003`、`2A25` `250519`、`2A27` `V2.0`、`2A26` `2671`、`2A28` `A.7.0.6`、`2A50` PnP ID | 稳定识别机型 |
| `0x180F` | Battery Service | `2A19` Battery Level (read\|notify)、**`2BED` Battery Level Status** (read\|notify, 3 B) | `2BED` 为 `RC003` 独有，按 BAS v1.1 解码外部电源与充电状态 |
| `0x1812` | HID over GATT | Report Map + Input Reports (`0x01`, `0x06`, `0x07`, `0x08`) | OS HID 栈接管，macOS 走 `IOHIDManager` 读取 |
| `AB5E0001-5A21-4F05-BC7D-AF01F617B664` | **Google ATVV v1.0** | `AB5E0002` (write / write-nr)、`AB5E0003` (notify, 音频)、`AB5E0004` (notify, 控制) | 语音主通道，详见 §6 |
| `8A7A0001-2C42-C2A2-0F36-41928C259B78` | 小米私有服务 | `0101`/`0111` (write-nr)、`0102`/`0103`/`0112` (notify) | 默认订阅静默；未知协议，**勿盲写**以防触发重置/OTA |
| `0x01BF` | OnMicro 厂商服务 | `0001` (write-nr) | 仅写无通知 |
| `0xFE59` | OnMicro OTA / DFU | `8EC90001` (write\|notify)、`8EC90002` (write-nr)、`0003` (`"Version1.0"`)、`FF02` (write-nr)、`FF03` (notify) | 固件升级通道 |

---

## 6. ATVV 语音协议与原厂固件硬边界

已验证握手与音频格式：
1. 订阅 `AB5E0003`（音频）与 `AB5E0004`（控制）的 notify；
2. 写 `AB5E0002 = 0A 01 00 00 03 03`（`GET_CAPS` v1.0）→ 收到 `0B 01 00 00 03 00 78 00 00`（支持 8k/16kHz，`frame_size = 0x0078 = 120 B`）；
3. 物理按住语音键 → `CTL` 上报 `AUDIO_START`（`04 03 02 <session>`，HTT 模式，codec=`0x02` 16 kHz）→ 持续推送 120 字节音频帧；松开 → `CTL` 上报 `AUDIO_STOP`（`00 02`）。
4. **音频解码**：
   - 16 kHz、单声道、4-bit IMA/DVI ADPCM、**高 nibble 在前（high-nibble-first）**；
   - **无帧头（headerless）**：整帧 120 字节全为 ADPCM 数据 = 240 samples ≈ 15 ms；
   - **跨帧连续状态**：`predictor` 与 `step_index` 跨帧保持，仅在收到 `AUDIO_SYNC (0x0A)` 或会话重建时重置；后处理可加单点尖峰抑制 + `[0.25, 0.5, 0.25]` 3-tap 低通。

**已证实的原厂固件限制（路线 A 需在软件层绕过或接受）**：
- **仅支持按住说话（HTT）**：主机主动写 `MIC_OPEN (0x0C)` 虽然会收到 `STREAM_START session=0`，但遥控器不会吐出音频数据；因此“单击开关麦”无法直接靠遥控器麦克风实现。
- **长按约 60 秒断流**：物理语音会话拒绝 `MIC_EXTEND` 续租，长时间按住存在原厂会话上限。
- **音频批次缺失**：`remote-mic-app` 在 macOS 实测存在 4%–16% 的接收批次少于理论值（例如 10 s 少约 825 ms），导致长句首尾缺字；尚未通过 HCI 抓包定性是空口丢包、CoreBluetooth 调度还是遥控器端降速，后续自研时值得用轻量专用采集验证。

---

## 7. 零拆机实测清单

- [x] **13 键并发 / 鬼影矩阵实测**（2026-12-21 完成，见 [实测报告](experiments/2026-12-21-hid-matrix-report.md)）：13/13 单键边沿正常；**实测严格 `1KRO`（22/22 双键无并发帧）**，三键测试取消；Report ID `6/7/8` 为 0 次。
- [x] **Type-C 接口验证**（2026-12-21 完成）：使用可传数据的 Type-C 线接入 Mac（充电灯亮），完整 `ioreg -p IOUSB` 树与 `/dev/cu.*` 均无新增枚举，**确认为纯充电口**。
- [ ] **`2BED` 充电状态实测**：本机 CoreBluetooth 读取并订阅 `180F / 2BED`，插拔 Type-C 充电线记录真实字节变化。
- [ ] **红外管实测**：手机摄像头对准顶部按电源/各键，记录蓝牙已连接 vs 未连接状态下红外是否发波。
- [ ] **NFC 标签探查**：手机 NFC Tools 读取芯片类型（NTAG21x?）、NDEF 内容以及是否处于只读锁定状态。
