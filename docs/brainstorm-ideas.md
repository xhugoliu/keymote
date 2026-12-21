# 脑暴灵感池（Brainstorm Vault）

> 本文档用于尽量完整地记录早期探索阶段冒出的所有好点子、跨项目借鉴思路与交互实验，**不代表承诺全部实现**。后续进入开发阶段时再从中做减法、挑出最契合手感的子集落地。

---

## 一、从 `Touckey` 沉淀下来的 5 个核心借鉴

参考自有项目 [xhugoliu/touckey](https://github.com/xhugoliu/touckey)（Android 蓝牙 HID 可编程触屏输入表面，尤其是其 `LabInteraction`、`BehaviorReducer`、`ModifierMode` 与 `SurfaceSchema` 设计）：

1. **双 5×5 中心归位虚拟键盘（秒杀传统 14 列全键盘 OSK）**
   - 把全键盘拆成 `Left 5×5` + `Right 5×5`（外加 `Fn/Num` 5×5、`MouseNav` 5×5），**光标默认落在中心格 `[2,2]`**，四个角固定放置 `Alt / Shift / Cmd / Ctrl`。
   - 相比传统 14 列全键盘动辄横移 9 步，5×5 矩阵内任意键距中心最多横 2 步 + 纵 2 步；配合一键切半区（或自动归中 / 边缘环绕），平均 2～3 下方向键即可敲出任意字母或组合快捷键。
   - 复用 `MouseNav` 的十字靶心思路（中心 `M1`、上下左右 + `PgUp/PgDn/Home/End`、四角 `M2/M3/M4/M5` 含浏览器前进后退），在不开网格指针时也能顺手处理文章/网页导航与点击。
2. **「单次预武装 (`Preset`) + 持续锁定 (`Locked`)」双态修饰键**
   - 融合 `Touckey` 的 `armedModifiers`（敲完下一键自动释放）与 `lockedModifiers`（持续保持直到再次点击释放）：
     - 修饰键三态循环：`关 → 单次粘滞 (Sticky) → 持续锁定 (Lock) → 关`；
     - 既能一口气按出 `Cmd+C` / `Cmd+W` / `Cmd+L`，也能在严格 1KRO 遥控器上完成 `Cmd+Tab+Tab` 选窗口、`Shift+←←←` 连续选字。
3. **声明式状态差分器（State-Diffing Action Emitter）彻底防卡键**
   - 借鉴 `labStateTransitionActions(previousStates, nextStates)`：不散落调用孤立的 `keyDown`/`keyUp`，而是维护期望按住集合，每次状态切换做集合差分并按逆序释放。
   - 蓝牙断连、系统休眠、切层、或口袋盲操按乱一键复位时，只需将期望状态置空，即可在逻辑上杜绝 `Cmd`/`Shift`/鼠标键卡死。
4. **以 `Base` 为中心的对称短滑轨 + 一键归中**
   - 借鉴 `Touckey` 中央竖条 `Fn ← Base → Mouse` 与点击归中设计：将常驻层压缩成少量对称槽位（例如 `窗口/系统 ← 浏览 Base → 工具/导航`），设一颗锚点键无条件一键回 `Base`，避免揣口袋盲操迷路。
5. **纯函数 `BehaviorReducer` + 统一 `InputAction` 管道 + 默认布局即内置 Profile**
   - 将硬件输入适配、行为状态机、动作分发器与 OS 注入彻底分层；
   - 默认键位与用户自定义配置走同一套 schema/runtime，既方便纯逻辑单测，也为未来接入其他蓝牙遥控器/翻页笔/单手小手柄预留天然扩展位。

---

## 二、围绕「冬天揣口袋盲操 + macOS 屏幕画布」发散的 10 个点子

6. **可视化时间槽长按（Hold-Stage Progress Bar）——用时间轴补偿 1KRO**
   - 1KRO 无法双键并发，但按住时长连续可控。长按某颗功能键时，屏幕底部弹出极简多段进度条（如 `短按: 回 Base` → `0.35s: 虚拟键盘` → `0.75s: 网格指针` → `1.2s: 口袋锁`），眼睛看着高亮滑到目标槽即松手——彻底消灭“盲猜按够毫秒数没”的挫败感。
7. **阅读专属：变速平滑像素滚屏 + 惯性阻尼**
   - 直接用 macOS `CGEvent` 发送像素级连续滚轮事件，而非顿挫地连发方向键；
   - 支持缓入加速曲线（轻点微调、按住 0.4s 后顺滑加速、松手轻微阻尼），甚至允许 `Vol±` 动态切换阅读滚速档位（精读慢滚 / 扫文快滚）。
8. **Ping-Pong 一键往返切窗（`A ↔ B`）**
   - 浏览文章配笔记、看文档配对话时，高频动作往往只是在最近两个窗口之间反复切换；
   - 独立给一个最高频手势做 `A ↔ B` 秒切，把 `← / →` 留给 [filmwm](https://github.com/xhugoliu/filmwm) 整条胶片流的横向遍历。
9. **AI / 对话浏览专用层 + 虚拟键盘高频微回复槽**
   - 面向终端/聊天/AI 编程界面：`↑↓` 滚消息、`←→` 切会话/窗口、`Voice` 唤醒第三方语音说需求、`OK` 发送/Accept、`Back` 取消/打断 (`Esc`/`Ctrl+C`)；
   - 虚拟键盘附带一行高频微回复/短指令槽（如 `继续` / `提交` / `y` / `n` / `Enter`），安静场景下懒得开口也能两下回复完。
10. **零打扰边缘状态信号（2px 屏幕光带 + 轻音阶反馈）**
    - 揣口袋盲操时不想频繁弹出大窗挡内容，可在屏幕最底边绘制一条 2px 极细色带区分状态（静默浏览 / 窗口层 / 修饰键已锁定 / 语音唤醒 / 口袋锁定），可选叠加极轻的不同音高提示音，余光一扫即可确认状态。
11. **口袋防误触锁（Pocket Guard）**
    - 起身走动或衣物挤压口袋极易误压按键导致页面乱滚或误触链接；
    - 通过特定手势（如三连击或长按 `Power`）进入口袋锁定态，期间静默吞掉所有按键并显示极小锁定角标，直到特定解锁序列（如 `Power → OK`）恢复。
12. **AX 语义焦点跳跃（Accessibility Jump，网格指针的轻量搭档）**
    - 复用 `filmwm` 积累的 macOS `AXUIElement` 经验：面对对话框「确认/取消」、消息「复制/重试」、网页标签等明确按钮，可尝试扫描当前窗口可点击 AX 元素，直接用方向键跳高亮框 + `OK` 点击（或一键发 `f` 联动浏览器 Vimium）；与内置网格指针形成互补。
13. **语音误识别的一键纠错流**
    - 第三方语音输入法偶尔识别错字且手在口袋里不想掏出来手改，可配一个顺手的回撤手势（如 `Back` 双击触发撤销/清空最近输入，紧接语音键重说），降低语音容错成本。
14. **本地 IPC (`keymotectl`) 与遥测联动**
    - 延续 `filmwmctl` 的 Unix Socket 思路，允许外部脚本/终端 Hook 主动通知 `Keymote` 切层或弹出状态提示；
    - 可选输出物理按键事件流对接 [keypulse](https://github.com/xhugoliu/keypulse)，用真实热力图反推哪些键在口袋里最顺手、哪些层设计冗余。
15. **视觉剪贴板 / 摘录暂存队列**
    - 浏览文章时一键收集当前 URL 或选中句子进临时队列；切到对话或笔记窗口后，唤出迷你方向键列表选一条按 `OK` 直接粘贴，全程零键鼠。

---

## 三、与已有个人项目生态的串联地图

| 项目 | 角色 | 与 `Keymote` 的潜在化学反应 |
| --- | --- | --- |
| [p31n](https://github.com/xhugoliu/p31n) / [p31n-insight](https://github.com/xhugoliu/p31n-insight) | 31 键 ZMK 键盘与 Swift 蓝牙遥测 | 复用多层键位哲学、Swift 原生菜单栏 + CoreBluetooth 工程组织与探针打包模式 |
| [touckey](https://github.com/xhugoliu/touckey) | Android 蓝牙 HID 触屏输入面 | 复用双 5×5 中心归位键盘、Preset/Locked 修饰键、状态差分防卡键、对称层轨与纯函数 `BehaviorReducer` 架构 |
| [clickey](https://github.com/xhugoliu/clickey) | 分层网格键盘控光标 | 复用纯函数 `Region` 递归裁剪核心算法，在 `Keymote` 内内置轻量 Swift 网格指针（低优先级） |
| [filmwm](https://github.com/xhugoliu/filmwm) | macOS 横向胶片流窗口管理器 | 通过 `filmwmctl` Unix Socket 直接实现单手丝滑横滑切窗、调宽与全宽切换 |
| [keypulse](https://github.com/xhugoliu/keypulse) | 跨固件按键遥测工具链 | 采集遥控器 13 键使用热力图与按住时长，数据驱动优化口袋盲操键位 |
| [clawdock](https://github.com/xhugoliu/clawdock) | 随编程会话反应的桌宠 | 趣味彩蛋：后续可通过本地 IPC 让桌宠响应遥控器语音/审批/切换状态 |
