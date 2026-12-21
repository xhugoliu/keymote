# 社区 `RC003` 项目巡礼与创意拆解

> 整理时间：2026-12-21。不看 Star 热度、只按**思路与创意密度**筛选 GitHub 上围绕小米蓝牙遥控器 2 / 2 Pro（`RC001` / `RC003`）的非 `SayAll` 社区项目，提炼对 `Keymote` 有启发的设计与工程巧思。

---

## 1. 最贴近 `Keymote` 方向的 macOS 深度控制台

### [godarrenw/mi_remote_control](https://github.com/godarrenw/mi_remote_control)（MiRemote · Swift 6 零依赖）
目前 macOS 上思路最接近“万能控制器”而非“单纯无线麦”的开源项目，几个设计很值得借鉴：
- **二维窗口选择器浮层**：按菜单键弹出浮层，**左右选窗口、上下切换范围（当前 App 窗口 ↔ 所有 App 窗口）**，OK 确认、返回退出；
- **AX 自动找输入框（`FocusInput`）**：通过 `AXUIElement` 树直接寻找当前窗口的 `AXTextArea`/`AXTextField` 并拉回焦点（找不到才坐标兜底），解决“刚滚完文章想说话，焦点不在输入框”的痛点；
- **超时自动回安全态**：临时接管模式（如窗口选择/调度中心）超过 20 秒无操作自动退回默认态，防止盲操忘记自己卡在某个模式；
- **音量± 在模式内变身“同级切换键”**：平时跟键帽一致调音量，切进 App 控制模式后，最容易盲摸的右侧一体长条 `Vol+/Vol-` 变成 **上一个/下一个（Tab / 会话 / 章节 / Agent）**；
- **长按 `Home` 呼出当前 App 的键位教程浮层**，并且同样强调默认配置**全序列化、零同按组合**。

### [tokenzz-vip/RcHarness](https://github.com/tokenzz-vip/RcHarness)（Swift · macOS）
- 专门围绕 **AI Harness 应用**（ChatGPT / Claude / Cursor / DeepSeek / OpenCode）切分：清晰把按键拆成 **全局固定键（电源/主页/TV/语音）** + **随应用自动切换的局部键**，并支持一键唤出运行中的目标应用卡片列表。

---

## 2. 语音交互与“离键闭环”巧思

### [richlearntodo-debug/vibe-flow](https://github.com/richlearntodo-debug/vibe-flow)（Vibe Link V2 · Windows）
- **Smart Focus（目标输入框学习）**：先让软件记住当前应用的输入区位置，后续遥控器唤醒语音前先自动恢复输入焦点；
- **Live HUD + Context Deck**：屏幕常驻轻状态指示 + 上下文动作面板，强调“少找窗口、少猜状态”；
- **离键闭环防翻车**：松开语音键只出字、不自动按回车，目视确认无误后手动按 `OK` 发送。

### [ericyangpan/mi-remote-helper](https://github.com/ericyangpan/mi-remote-helper)（Swift · macOS）
- **Whisper Mode（低声/耳语增益模式）**：晚上或安静环境凑近轻声说话时自动拉高收音增益；
- **语音键短按 / 双击独立复用**：长按走语音，短按和双击不浪费，可独立绑定常规快捷动作。

### [VVnx/simple-control](https://github.com/VVnx/simple-control)（C · macOS，冷门但底层很硬）
- 构建 CoreAudio 虚拟麦时**主动声明为“蓝牙麦克风”设备类型**，绕过部分会过滤通用虚拟声卡的第三方输入法限制（如果 `Keymote` 未来做 ATVV 无线麦，这是一条极具价值的避坑经验）。

---

## 3. 意想不到的跨界脑洞

### [jdxiaohuozi/tapdrop](https://github.com/jdxiaohuozi/tapdrop)（碰传 · TapDrop · Python，★2）
- **把遥控器里那张无源 NFC 贴纸玩出花**：Mac 本身没有 NFC 读卡器，作者在 Mac 上起一个零依赖局域网 HTTP 服务，把局域网地址写进遥控器 NFC 标签（若原厂只读锁死，背面贴一张 NTAG213/215 贴纸同理），实现 **手机一碰遥控器 → 打开传输页 → Wi-Fi 直传文件/文字到 Mac**（华为/荣耀碰传思路）。
- **延伸脑洞**：同样思路可以做成 **“手机一碰遥控器，把手机正在看的文章 URL 推送到 Mac 浏览器打开，立刻揣起遥控器在大屏上刷”**。

### [dengcb/weixin-reader-desktop](https://github.com/dengcb/weixin-reader-desktop)（艾特阅读 · Tauri/Rust）
- 直接在桌面电子书阅读器内原生集成了 `RC003` HID + ATVV，做了 **遥控器本地语音识别翻页词** + **TV 键长短按分流切书城浮层**；印证了遥控器在**纯阅读场景**的极高契合度。

### [kingcharleslzy-ai/sentetrader](https://github.com/kingcharleslzy-ai/sentetrader)（AI 交易助理）
- 在多栏界面中内置 `RC003` 支持，有两个细节很值得抄：
  1. **就近滚动容器探测**：从当前焦点元素向上寻找最近的可滚动容器再滚（适合左侧会话列表 + 右侧对话正文这类多栏界面）；
  2. **危险操作白名单隔离**：遥控器激活键绝不误触破坏性/确认类高危按钮（对口袋盲操防误触同样有借鉴意义）。

### [leowzz/axonkey](https://github.com/leowzz/axonkey)（Tauri + Rust）
- **SVG 自描述设备模型（`rc003.svg`）**：一份 SVG 同时内嵌设备外观矢量图、按钮热区坐标、HID VID/PID 与 Report 解析规则，一份资产同时驱动 UI 示意与底层映射；
- **丰富动作类型**：除快捷键外，把**常用提示词注入、`runCommand` 后台脚本、HTTP Webhook** 全做成一等动作；
- **可视化“边按边建键”向导**：方便后续扩展其他低成本蓝牙遥控器/旋钮/小键盘。

### [HZDavy/MoteDeck](https://github.com/HZDavy/MoteDeck) & [ZSTDJan/windows-remote-mic-app](https://github.com/ZSTDJan/windows-remote-mic-app)（Windows）
- **电脑 + 智能家居统一掌中中枢**（MoteDeck + OpenMexia）：按住语音键不仅能给电脑打字，还能顺手一句话控制屋里的米家灯光/空调；
- **联动自动化启动器**（windows-remote-mic-app + Quicker）：在 macOS 上对应 **Raycast / Shortcuts / Alfred** 深度链接或 CLI，一个键撬动整套现有工作流。

### [cuicui-V5/RemoteMapper-ESP32](https://github.com/cuicui-V5/RemoteMapper-ESP32) & [ncmro7/MI-RC003-ESP32-Bridge](https://github.com/ncmro7/MI-RC003-ESP32-Bridge)（ESP32-S3 硬件桥接参考）
- 虽然 `Keymote` 当前不走路线 B，但这两个项目有两个亮点值得一提：
  - **WebUSB / WebSerial 浏览器免装软件配 5 层宏**（类 VIA 体验）；
  - **局域网 WOL 远程开机**（在客厅/床边按遥控器电源键直接把电脑远程唤醒）。

---

## 4. 对 `Keymote` 最值得吸收的 6 条精华

1. **`AXUIElement` 自动找输入框 / 恢复焦点**（来自 `mi_remote_control` & `vibe-flow`）：揣口袋滚完长文章，按语音键前自动帮焦点回到输入区。
2. **二维窗口选择器 + `Vol±` 同级切换**（来自 `mi_remote_control`）：左右切窗、上下切范围；进模式后利用最容易盲摸的音量长条切 Tab / 会话。
3. **超时自动退回安全态**（来自 `mi_remote_control`）：任何临时浮层/模态层闲置 N 秒自动回 `Base`，防口袋盲操迷路。
4. **语音键短按/双击分流**（来自 `ericyangpan/mi-remote-helper`）：长按唤醒语音输入法，短按不浪费，可复用成确认或切层。
5. **联动 macOS 快捷指令 / Raycast URL / `runCommand` / Webhook**（来自 `axonkey` / `windows-remote-mic-app`）：不用把所有能力都写死进 `Keymote`。
6. **NFC 一碰传链接/文件彩蛋**（来自 `tapdrop`）：手机一碰遥控器把文章链接直接抛到 Mac 浏览器里，再把遥控器揣回兜里接着看。
