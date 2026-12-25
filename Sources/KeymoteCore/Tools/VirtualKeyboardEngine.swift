import Foundation

/// Screen-edge dock alignment for the floating non-activating Virtual Keyboard panel
/// (cycles clockwise-style: bottom -> top -> left -> right -> bottom).
public enum VirtualKeyboardDockPosition: String, Codable, Equatable, Hashable, Sendable {
    case bottom
    case top
    case left
    case right

    public var nextCycle: VirtualKeyboardDockPosition {
        switch self {
        case .bottom: return .top
        case .top: return .left
        case .left: return .right
        case .right: return .bottom
        }
    }

    public var displayLabel: String {
        switch self {
        case .bottom: return "底部"
        case .top: return "顶部"
        case .left: return "左侧"
        case .right: return "右侧"
        }
    }

    public var shortBadge: String {
        switch self {
        case .bottom: return "底"
        case .top: return "顶"
        case .left: return "左"
        case .right: return "右"
        }
    }
}

/// Independent 3-state latch for each left/right modifier key in the Virtual Keyboard.
public enum ModifierLatchState: String, Codable, Equatable, Hashable, Sendable {
    case off
    case sticky
    case locked

    public var nextCycle: ModifierLatchState {
        switch self {
        case .off: return .sticky
        case .sticky: return .locked
        case .locked: return .off
        }
    }

    public var badgeLabel: String? {
        switch self {
        case .off: return nil
        case .sticky: return "单"
        case .locked: return "锁"
        }
    }
}

/// Ordered badge projection of an active modifier for header HUD rendering.
public struct VirtualKeyboardModifierBadge: Equatable, Hashable, Sendable, Identifiable {
    public let modifier: ModifierKey
    public let state: ModifierLatchState

    public var id: ModifierKey { modifier }

    public init(modifier: ModifierKey, state: ModifierLatchState) {
        self.modifier = modifier
        self.state = state
    }
}

/// Semantic behavior of a single keycap inside a Virtual Keyboard orthographic grid.
public enum VirtualKeyboardKeyKind: Codable, Equatable, Hashable, Sendable {
    /// Standard ANSI logical key; merged with any active user modifiers.
    case key(KeyboardKey)
    /// Pre-composed symbol or shortcut chord (e.g., `!` = Shift+1, `截区` = ⇧⌘4), merged with active user modifiers.
    case chord(KeyChord)
    /// Independent left/right modifier latch (`off -> sticky -> locked -> off`).
    case modifier(ModifierKey)
    /// System media / volume / brightness key (supports hold-repeat for volume/brightness).
    case media(MediaKey)
    /// Built-in macOS system action (e.g., Mission Control).
    case systemAction(SystemAction)
    /// Clears all sticky and locked modifiers at once.
    case clearModifiers
    /// Switches macOS keyboard input source (e.g., ABC <-> WeType/Pinyin).
    case switchInputSource
    /// Cycles floating dock alignment across bottom -> top -> left -> right.
    case cycleDockPosition
    /// Moves floating keyboard to the next online display when multi-monitor is active.
    case switchMonitor
    /// Closes the Virtual Keyboard tool.
    case dismiss
}

/// One cell in a Virtual Keyboard orthographic layer.
public struct VirtualKeyboardCell: Codable, Equatable, Hashable, Sendable {
    public let label: String
    public let shiftedLabel: String?
    public let kind: VirtualKeyboardKeyKind

    public init(label: String, shiftedLabel: String? = nil, kind: VirtualKeyboardKeyKind) {
        self.label = label
        self.shiftedLabel = shiftedLabel
        self.kind = kind
    }

    public func displayLabel(shiftActive: Bool) -> String {
        if shiftActive, let shiftedLabel {
            return shiftedLabel
        }
        return label
    }

    public static func letter(_ lower: String, key: KeyboardKey) -> VirtualKeyboardCell {
        VirtualKeyboardCell(label: lower, shiftedLabel: lower.uppercased(), kind: .key(key))
    }

    public static func ansi(_ label: String, shifted: String? = nil, key: KeyboardKey) -> VirtualKeyboardCell {
        VirtualKeyboardCell(label: label, shiftedLabel: shifted, kind: .key(key))
    }

    public static func shiftedSymbol(_ label: String, baseKey: KeyboardKey) -> VirtualKeyboardCell {
        VirtualKeyboardCell(
            label: label,
            shiftedLabel: label,
            kind: .chord(KeyChord(modifiers: [.leftShift], key: baseKey))
        )
    }

    public static func modifier(_ mod: ModifierKey) -> VirtualKeyboardCell {
        VirtualKeyboardCell(label: mod.shortSymbol, kind: .modifier(mod))
    }

    public static func shortcut(_ label: String, modifiers: [ModifierKey], key: KeyboardKey) -> VirtualKeyboardCell {
        VirtualKeyboardCell(
            label: label,
            kind: .chord(KeyChord(modifiers: modifiers, key: key))
        )
    }

    public static func media(_ label: String, key: MediaKey) -> VirtualKeyboardCell {
        VirtualKeyboardCell(label: label, kind: .media(key))
    }

    public static func system(_ label: String, action: SystemAction) -> VirtualKeyboardCell {
        VirtualKeyboardCell(label: label, kind: .systemAction(action))
    }
}

/// One uniform rectangular (`rows × cols`) page (`页`) inside the Virtual Keyboard.
public struct VirtualKeyboardPageSpec: Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let rows: Int
    public let cols: Int
    public let cells: [VirtualKeyboardCell]

    public init(id: String, name: String, rows: Int, cols: Int, cells: [VirtualKeyboardCell]) {
        self.id = id
        self.name = name
        self.rows = max(1, rows)
        self.cols = max(1, cols)
        self.cells = cells
    }

    public func cell(row: Int, col: Int) -> VirtualKeyboardCell? {
        guard row >= 0, row < rows, col >= 0, col < cols else { return nil }
        let idx = row * cols + col
        guard idx >= 0, idx < cells.count else { return nil }
        return cells[idx]
    }
}

/// Complete configuration for the built-in D-Pad Virtual Keyboard tool.
public struct VirtualKeyboardConfig: Codable, Equatable, Sendable {
    public var pages: [VirtualKeyboardPageSpec]
    public var initialRow: Int
    public var initialCol: Int
    public var initialDockPosition: VirtualKeyboardDockPosition

    // Timing thresholds (ms)
    public var directionHoldJumpMs: Int
    public var okRepeatDelayMs: Int
    public var okRepeatIntervalMs: Int
    public var backRepeatDelayMs: Int
    public var backRepeatIntervalMs: Int
    public var homeRepeatDelayMs: Int
    public var homeRepeatIntervalMs: Int
    public var closeHoldDockMs: Int

    // Physical RC003 shortcut bindings inside the tool
    public var closeKey: KeyID
    public var confirmKey: KeyID
    public var backspaceKey: KeyID
    public var spaceKey: KeyID
    public var returnKey: KeyID
    public var prevPageKey: KeyID
    public var nextPageKey: KeyID

    public init(
        pages: [VirtualKeyboardPageSpec],
        initialRow: Int = 1,
        initialCol: Int = 4,
        initialDockPosition: VirtualKeyboardDockPosition = .bottom,
        directionHoldJumpMs: Int = 200,
        okRepeatDelayMs: Int = 260,
        okRepeatIntervalMs: Int = 75,
        backRepeatDelayMs: Int = 240,
        backRepeatIntervalMs: Int = 65,
        homeRepeatDelayMs: Int = 260,
        homeRepeatIntervalMs: Int = 75,
        closeHoldDockMs: Int = 240,
        closeKey: KeyID = .tv,
        confirmKey: KeyID = .ok,
        backspaceKey: KeyID = .back,
        spaceKey: KeyID = .home,
        returnKey: KeyID = .menu,
        prevPageKey: KeyID = .volUp,
        nextPageKey: KeyID = .volDown
    ) {
        self.pages = pages
        self.initialRow = initialRow
        self.initialCol = initialCol
        self.initialDockPosition = initialDockPosition
        self.directionHoldJumpMs = max(1, directionHoldJumpMs)
        self.okRepeatDelayMs = max(1, okRepeatDelayMs)
        self.okRepeatIntervalMs = max(1, okRepeatIntervalMs)
        self.backRepeatDelayMs = max(1, backRepeatDelayMs)
        self.backRepeatIntervalMs = max(1, backRepeatIntervalMs)
        self.homeRepeatDelayMs = max(1, homeRepeatDelayMs)
        self.homeRepeatIntervalMs = max(1, homeRepeatIntervalMs)
        self.closeHoldDockMs = max(1, closeHoldDockMs)
        self.closeKey = closeKey
        self.confirmKey = confirmKey
        self.backspaceKey = backspaceKey
        self.spaceKey = spaceKey
        self.returnKey = returnKey
        self.prevPageKey = prevPageKey
        self.nextPageKey = nextPageKey
    }

    /// Canonical display & synthesis order for left/right modifiers aligned with `p31n` outer-to-inner symmetry:
    /// `左⌥ 左⌘ 左⇧ 左⌃ | fn | 右⌃ 右⇧ 右⌘ 右⌥`
    public static let canonicalModifierOrder: [ModifierKey] = [
        .leftOption, .leftCommand, .leftShift, .leftControl,
        .fn,
        .rightControl, .rightShift, .rightCommand, .rightOption,
    ]

    /// Shared symmetric 10-column bottom modifier row aligned 1-to-1 with `p31n`'s top row
    /// (`Q=左⌥  W=左⌘  E=左⇧  R=左⌃  T=fn  |  Y=清饰  U=右⌃  I=右⇧  O=右⌘  P=右⌥`).
    public static let sharedModifierRow: [VirtualKeyboardCell] = [
        .modifier(.leftOption),
        .modifier(.leftCommand),
        .modifier(.leftShift),
        .modifier(.leftControl),
        .modifier(.fn),
        VirtualKeyboardCell(label: "清饰", kind: .clearModifiers),
        .modifier(.rightControl),
        .modifier(.rightShift),
        .modifier(.rightCommand),
        .modifier(.rightOption),
    ]

    /// Default RC003 10×4 uniform orthographic layout across 4 pages (`页`) tailored to `p31n` muscle memory:
    /// 1. `字母`: Authentic QWERTY (`Q-P` / `A-;` with Shuangpin `;` / `Z-/`) + `p31n` modifier row
    /// 2. `数符`: Left 5×3 all remaining ASCII & Shift symbols + Right 5×3 `p31n` (`fn3_layer`) 3×3 numpad (`+ 7 8 9 *` / `- 4 5 6 /` / `0 1 2 3 .`)
    /// 3. `导航`: Left 5×3 `p31n` (`fn7_layer`) cross-nav & edits + Right 5×3 `p31n` (`fn5_layer`) volume/mute/brightness/media/screenshots/controls
    /// 4. `功能`: Left 5×3 `p31n` (`fn4_layer`) `F1–F12` 5-col grid + Right 5×3 `F13–F20` & quick shortcuts/controls
    public static func rc003Default() -> VirtualKeyboardConfig {
        let lettersPage = VirtualKeyboardPageSpec(
            id: "letters",
            name: "字母",
            rows: 4,
            cols: 10,
            cells: [
                // Row 0: Q W E R T | Y U I O P
                .letter("q", key: .q), .letter("w", key: .w), .letter("e", key: .e), .letter("r", key: .r), .letter("t", key: .t),
                .letter("y", key: .y), .letter("u", key: .u), .letter("i", key: .i), .letter("o", key: .o), .letter("p", key: .p),
                // Row 1: A S D F G | H J K L ;
                .letter("a", key: .a), .letter("s", key: .s), .letter("d", key: .d), .letter("f", key: .f), .letter("g", key: .g),
                .letter("h", key: .h), .letter("j", key: .j), .letter("k", key: .k), .letter("l", key: .l), .ansi(";", shifted: ":", key: .semicolon),
                // Row 2: Z X C V B | N M , . /
                .letter("z", key: .z), .letter("x", key: .x), .letter("c", key: .c), .letter("v", key: .v), .letter("b", key: .b),
                .letter("n", key: .n), .letter("m", key: .m), .ansi(",", shifted: "<", key: .comma), .ansi(".", shifted: ">", key: .period), .ansi("/", shifted: "?", key: .slash),
            ] + sharedModifierRow
        )

        let numSymPage = VirtualKeyboardPageSpec(
            id: "numsym",
            name: "数符",
            rows: 4,
            cols: 10,
            cells: [
                // Row 0: ! @ # $ % | + 7 8 9 *
                .shiftedSymbol("!", baseKey: .digit1), .shiftedSymbol("@", baseKey: .digit2), .shiftedSymbol("#", baseKey: .digit3), .shiftedSymbol("$", baseKey: .digit4), .shiftedSymbol("%", baseKey: .digit5),
                .shiftedSymbol("+", baseKey: .equal), .ansi("7", key: .digit7), .ansi("8", key: .digit8), .ansi("9", key: .digit9), .shiftedSymbol("*", baseKey: .digit8),
                // Row 1: ^ & ( ) \ | - 4 5 6 /
                .shiftedSymbol("^", baseKey: .digit6), .shiftedSymbol("&", baseKey: .digit7), .shiftedSymbol("(", baseKey: .digit9), .shiftedSymbol(")", baseKey: .digit0), .ansi("\\", shifted: "|", key: .backslash),
                .ansi("-", shifted: "_", key: .minus), .ansi("4", key: .digit4), .ansi("5", key: .digit5), .ansi("6", key: .digit6), .ansi("/", shifted: "?", key: .slash),
                // Row 2: ` = [ ] ' | 0 1 2 3 .
                .ansi("`", shifted: "~", key: .grave), .ansi("=", shifted: "+", key: .equal), .ansi("[", shifted: "{", key: .leftBracket), .ansi("]", shifted: "}", key: .rightBracket), .ansi("'", shifted: "\"", key: .quote),
                .ansi("0", key: .digit0), .ansi("1", key: .digit1), .ansi("2", key: .digit2), .ansi("3", key: .digit3), .ansi(".", shifted: ">", key: .period),
            ] + sharedModifierRow
        )

        let navSystemPage = VirtualKeyboardPageSpec(
            id: "nav",
            name: "导航",
            rows: 4,
            cols: 10,
            cells: [
                // Row 0: Home Esc ↑ Tab PgUp | 截全 截区 音- 静音 音+
                .ansi("Home", key: .home), .ansi("Esc", key: .escape), .ansi("↑", key: .upArrow), .ansi("Tab", key: .tab), .ansi("PgUp", key: .pageUp),
                .shortcut("截全", modifiers: [.leftShift, .leftCommand], key: .digit3),
                .shortcut("截区", modifiers: [.leftShift, .leftCommand], key: .digit4),
                .media("音-", key: .volumeDown), .media("静音", key: .mute), .media("音+", key: .volumeUp),
                // Row 1: ⌫ ← Space → ↩ | 亮- 截栏 上曲 播停 下曲
                .ansi("⌫", key: .delete), .ansi("←", key: .leftArrow), .ansi("Space", key: .space), .ansi("→", key: .rightArrow), .ansi("↩", key: .return),
                .media("亮-", key: .brightnessDown),
                .shortcut("截栏", modifiers: [.leftShift, .leftCommand], key: .digit5),
                .media("上曲", key: .previousTrack), .media("播停", key: .playPause), .media("下曲", key: .nextTrack),
                // Row 2: End ⌦ ↓ 中英 PgDn | 亮+ 调度 聚焦 移位 切屏
                .ansi("End", key: .end), .ansi("⌦", key: .forwardDelete), .ansi("↓", key: .downArrow),
                VirtualKeyboardCell(label: "中英", kind: .switchInputSource), .ansi("PgDn", key: .pageDown),
                .media("亮+", key: .brightnessUp), .system("调度", action: .missionControl),
                .shortcut("聚焦", modifiers: [.leftCommand], key: .space),
                VirtualKeyboardCell(label: "移位", kind: .cycleDockPosition),
                VirtualKeyboardCell(label: "切屏", kind: .switchMonitor),
            ] + sharedModifierRow
        )

        let functionPage = VirtualKeyboardPageSpec(
            id: "function",
            name: "功能",
            rows: 4,
            cols: 10,
            cells: [
                // Row 0: F1 - F5 | F13 - F17
                .ansi("F1", key: .f1), .ansi("F2", key: .f2), .ansi("F3", key: .f3), .ansi("F4", key: .f4), .ansi("F5", key: .f5),
                .ansi("F13", key: .f13), .ansi("F14", key: .f14), .ansi("F15", key: .f15), .ansi("F16", key: .f16), .ansi("F17", key: .f17),
                // Row 1: F6 - F10 | F18 - F20 剪贴 中英
                .ansi("F6", key: .f6), .ansi("F7", key: .f7), .ansi("F8", key: .f8), .ansi("F9", key: .f9), .ansi("F10", key: .f10),
                .ansi("F18", key: .f18), .ansi("F19", key: .f19), .ansi("F20", key: .f20),
                .shortcut("剪贴", modifiers: [.leftCommand], key: .semicolon),
                VirtualKeyboardCell(label: "中英", kind: .switchInputSource),
                // Row 2: F11 F12 Esc Tab ↩ | 聚焦 调度 移位 切屏 退出
                .ansi("F11", key: .f11), .ansi("F12", key: .f12), .ansi("Esc", key: .escape), .ansi("Tab", key: .tab), .ansi("↩", key: .return),
                .shortcut("聚焦", modifiers: [.leftCommand], key: .space),
                .system("调度", action: .missionControl),
                VirtualKeyboardCell(label: "移位", kind: .cycleDockPosition),
                VirtualKeyboardCell(label: "切屏", kind: .switchMonitor),
                VirtualKeyboardCell(label: "退出", kind: .dismiss),
            ] + sharedModifierRow
        )

        return VirtualKeyboardConfig(
            pages: [lettersPage, numSymPage, navSystemPage, functionPage],
            initialRow: 1,
            initialCol: 4
        )
    }

    /// Generates a 13-key reference summary for the unified full-screen Overview (`总览`).
    public func keymapReference() -> HUDToolReference {
        var slots: [KeyID: HUDKeySlotSummary] = [:]

        func setSlot(
            _ key: KeyID,
            primary: String,
            tap: String? = nil,
            doubleTap: String? = nil,
            hold: String? = nil,
            holdMode: HUDHoldMode? = nil
        ) {
            slots[key] = HUDKeySlotSummary(
                key: key,
                primaryLabel: primary,
                secondaryLabel: hold.map { "长:\($0)" },
                tapLabel: tap,
                doubleTapLabel: doubleTap,
                holdLabel: hold,
                holdMode: holdMode,
                isPressed: false
            )
        }

        setSlot(.up, primary: "上移/跳顶", tap: "上移 1 格", hold: "跳顶行/修饰", holdMode: .trigger)
        setSlot(.down, primary: "下移/修饰", tap: "下移 1 格", hold: "跳修饰/顶行", holdMode: .trigger)
        setSlot(.left, primary: "左移/半行", tap: "左移 1 格", hold: "左跳半行", holdMode: .trigger)
        setSlot(.right, primary: "右移/半行", tap: "右移 1 格", hold: "右跳半行", holdMode: .trigger)
        setSlot(confirmKey, primary: "确认/修饰", tap: "输入/切修饰", hold: "连发输入", holdMode: .repeat)
        setSlot(backspaceKey, primary: "退格", tap: "退格 ⌫", hold: "连续退格", holdMode: .repeat)
        setSlot(spaceKey, primary: "空格", tap: "空格 Space", hold: "连发空格", holdMode: .repeat)
        setSlot(returnKey, primary: "回车", tap: "回车 ↩")
        setSlot(prevPageKey, primary: "上一页", tap: "上一页")
        setSlot(nextPageKey, primary: "下一页", tap: "下一页")
        setSlot(closeKey, primary: "退出/移位", tap: "退出键盘", hold: "移位(下上左右)", holdMode: .trigger)

        return HUDToolReference(
            id: .virtualKeyboard,
            name: ToolID.virtualKeyboard.displayName,
            symbolName: "keyboard",
            accentHex: "#32ADE6",
            subtitle: "4 页 10×4 正交 QWERTY · p31n 对称左右修饰键与九宫格（全量接管）",
            keySummaries: slots
        )
    }
}

public enum VirtualKeyboardTimerKind: String, CaseIterable, Hashable, Sendable {
    case directionHold
    case keyRepeat
    case closeHold
}

public enum VirtualKeyboardInput: Equatable, Sendable {
    case keyEdge(PhysicalKeyEdge)
    case timerFired(VirtualKeyboardTimerKind, atNs: UInt64)
    case cancel
}

public enum VirtualKeyboardEffect: Equatable, Sendable {
    case emitChord(KeyChord)
    case emitMedia(MediaKey)
    case emitSystemAction(SystemAction)
    case switchInputSource
    case switchMonitor(nextIndex: Int)
    case scheduleTimer(VirtualKeyboardTimerKind, fireAtNs: UInt64)
    case cancelTimer(VirtualKeyboardTimerKind)
    case flashHint(String)
    case dismissed
}

/// Immutable read-only UI projection emitted by `VirtualKeyboardEngine`.
public struct VirtualKeyboardSnapshot: Equatable, Sendable {
    public let pageIndex: Int
    public let pageName: String
    public let pageNames: [String]
    public let rows: Int
    public let cols: Int
    public let cells: [VirtualKeyboardCell]
    public let cursorRow: Int
    public let cursorCol: Int
    public let modifierStates: [ModifierKey: ModifierLatchState]
    public let activeModifiers: [VirtualKeyboardModifierBadge]
    public let isShiftActive: Bool
    public let dockPosition: VirtualKeyboardDockPosition
    public let pressedCellIndex: Int?
    public let monitorIndex: Int
    public let monitorCount: Int
    public let isDone: Bool

    public init(
        pageIndex: Int,
        pageName: String,
        pageNames: [String],
        rows: Int,
        cols: Int,
        cells: [VirtualKeyboardCell],
        cursorRow: Int,
        cursorCol: Int,
        modifierStates: [ModifierKey: ModifierLatchState],
        activeModifiers: [VirtualKeyboardModifierBadge],
        isShiftActive: Bool,
        dockPosition: VirtualKeyboardDockPosition,
        pressedCellIndex: Int?,
        monitorIndex: Int,
        monitorCount: Int,
        isDone: Bool
    ) {
        self.pageIndex = pageIndex
        self.pageName = pageName
        self.pageNames = pageNames
        self.rows = rows
        self.cols = cols
        self.cells = cells
        self.cursorRow = cursorRow
        self.cursorCol = cursorCol
        self.modifierStates = modifierStates
        self.activeModifiers = activeModifiers
        self.isShiftActive = isShiftActive
        self.dockPosition = dockPosition
        self.pressedCellIndex = pressedCellIndex
        self.monitorIndex = monitorIndex
        self.monitorCount = monitorCount
        self.isDone = isDone
    }

    public var cursorCellIndex: Int {
        cursorRow * cols + cursorCol
    }
}

public struct VirtualKeyboardOutput: Equatable, Sendable {
    public let effects: [VirtualKeyboardEffect]
    public let snapshot: VirtualKeyboardSnapshot

    public init(effects: [VirtualKeyboardEffect], snapshot: VirtualKeyboardSnapshot) {
        self.effects = effects
        self.snapshot = snapshot
    }
}

/// Pure, virtual-clock driven state machine for the built-in D-Pad Virtual Keyboard (`ToolID.virtualKeyboard`).
/// Zero I/O, timers, or macOS APIs — deterministically unit-testable in `KeymoteCoreTests`.
public struct VirtualKeyboardEngine: Equatable, Sendable {
    private enum ActivePress: Equatable, Sendable {
        case idle
        case direction(key: KeyID, dir: Direction2D, startRow: Int)
        case repeatingChord(key: KeyID, baseModifiers: [ModifierKey], logicalKey: KeyboardKey, intervalMs: Int, pressedCell: Int?)
        case repeatingMedia(key: KeyID, mediaKey: MediaKey, intervalMs: Int, pressedCell: Int?)
        case closePending
        case consumed(key: KeyID, pressedCell: Int?)
    }

    public let config: VirtualKeyboardConfig
    public private(set) var pageIndex: Int = 0
    public private(set) var cursorRow: Int
    public private(set) var cursorCol: Int
    public private(set) var modifierStates: [ModifierKey: ModifierLatchState] = [:]
    public private(set) var dockPosition: VirtualKeyboardDockPosition
    public private(set) var monitorIndex: Int
    public private(set) var monitorCount: Int
    public private(set) var isDone: Bool = false

    private var activePress: ActivePress = .idle

    public init(
        config: VirtualKeyboardConfig = .rc003Default(),
        monitorIndex: Int = 0,
        monitorCount: Int = 1
    ) {
        self.config = config
        self.monitorIndex = monitorIndex
        self.monitorCount = max(1, monitorCount)
        self.dockPosition = config.initialDockPosition

        if let first = config.pages.first {
            self.cursorRow = max(0, min(config.initialRow, first.rows - 1))
            self.cursorCol = max(0, min(config.initialCol, first.cols - 1))
            self.isDone = false
        } else {
            self.cursorRow = 0
            self.cursorCol = 0
            self.isDone = true
        }
    }

    public var snapshot: VirtualKeyboardSnapshot {
        buildSnapshot()
    }

    public mutating func setMonitorIndex(_ index: Int, count: Int) {
        monitorCount = max(1, count)
        monitorIndex = max(0, min(index, monitorCount - 1))
    }

    public mutating func handle(_ input: VirtualKeyboardInput) -> VirtualKeyboardOutput {
        var effects: [VirtualKeyboardEffect] = []

        switch input {
        case .keyEdge(let edge):
            guard !isDone else { return VirtualKeyboardOutput(effects: [], snapshot: buildSnapshot()) }
            switch edge.kind {
            case .down:
                handleKeyDown(edge, effects: &effects)
            case .up:
                handleKeyUp(edge, effects: &effects)
            }

        case .timerFired(let kind, let nowNs):
            guard !isDone else { return VirtualKeyboardOutput(effects: [], snapshot: buildSnapshot()) }
            handleTimerFired(kind, nowNs: nowNs, effects: &effects)

        case .cancel:
            if !isDone {
                dismissLocked(effects: &effects)
            }
        }

        return VirtualKeyboardOutput(effects: effects, snapshot: buildSnapshot())
    }

    // MARK: - Key Down / Up

    private mutating func handleKeyDown(_ edge: PhysicalKeyEdge, effects: inout [VirtualKeyboardEffect]) {
        let key = edge.key
        let nowNs = edge.timestampNs

        // Clean up any stale press before starting a new 1KRO key action.
        cancelActivePressTimers(effects: &effects)
        activePress = .idle

        // 1. Close / Reposition key (`TV`): short tap dismisses; hold cycles dock (bottom -> top -> left -> right)
        if key == config.closeKey {
            activePress = .closePending
            effects.append(.scheduleTimer(.closeHold, fireAtNs: addMs(nowNs, config.closeHoldDockMs)))
            return
        }

        // 2. D-Pad directional navigation: 0ms 1-step with wrap + hold jump/snap
        if let dir = Self.direction(for: key) {
            let startRow = cursorRow
            stepCursor(dir)
            activePress = .direction(key: key, dir: dir, startRow: startRow)
            effects.append(.scheduleTimer(.directionHold, fireAtNs: addMs(nowNs, config.directionHoldJumpMs)))
            return
        }

        // 3. Page switching (`Vol+` / `Vol-`) — preserves active modifiers and cursor slot
        if key == config.prevPageKey {
            cyclePage(step: -1, effects: &effects)
            activePress = .consumed(key: key, pressedCell: nil)
            return
        }
        if key == config.nextPageKey {
            cyclePage(step: 1, effects: &effects)
            activePress = .consumed(key: key, pressedCell: nil)
            return
        }

        // 4. Physical Backspace (`Back`): 0ms fire + hold repeat, inherits active modifiers
        if key == config.backspaceKey {
            let chord = composeAndConsumeModifiers(baseModifiers: [], key: .delete)
            effects.append(.emitChord(chord))
            activePress = .repeatingChord(
                key: key,
                baseModifiers: [],
                logicalKey: .delete,
                intervalMs: config.backRepeatIntervalMs,
                pressedCell: nil
            )
            effects.append(.scheduleTimer(.keyRepeat, fireAtNs: addMs(nowNs, config.backRepeatDelayMs)))
            return
        }

        // 5. Physical Space (`Home`): 0ms fire + hold repeat, inherits active modifiers
        if key == config.spaceKey {
            let chord = composeAndConsumeModifiers(baseModifiers: [], key: .space)
            effects.append(.emitChord(chord))
            activePress = .repeatingChord(
                key: key,
                baseModifiers: [],
                logicalKey: .space,
                intervalMs: config.homeRepeatIntervalMs,
                pressedCell: nil
            )
            effects.append(.scheduleTimer(.keyRepeat, fireAtNs: addMs(nowNs, config.homeRepeatDelayMs)))
            return
        }

        // 6. Physical Return (`Menu`): 0ms immediate Return, inherits active modifiers
        if key == config.returnKey {
            let chord = composeAndConsumeModifiers(baseModifiers: [], key: .return)
            effects.append(.emitChord(chord))
            activePress = .consumed(key: key, pressedCell: nil)
            return
        }

        // 7. Confirm (`OK`): activate highlighted cell
        if key == config.confirmKey {
            activateCurrentCell(nowNs: nowNs, effects: &effects)
            return
        }
    }

    private mutating func handleKeyUp(_ edge: PhysicalKeyEdge, effects: inout [VirtualKeyboardEffect]) {
        let key = edge.key

        switch activePress {
        case .idle:
            break

        case .direction(let heldKey, _, _):
            guard heldKey == key else { return }
            effects.append(.cancelTimer(.directionHold))
            activePress = .idle

        case .repeatingChord(let heldKey, _, _, _, _):
            guard heldKey == key else { return }
            effects.append(.cancelTimer(.keyRepeat))
            activePress = .idle

        case .repeatingMedia(let heldKey, _, _, _):
            guard heldKey == key else { return }
            effects.append(.cancelTimer(.keyRepeat))
            activePress = .idle

        case .closePending:
            guard key == config.closeKey else { return }
            dismissLocked(effects: &effects)

        case .consumed(let heldKey, _):
            guard heldKey == key else { return }
            activePress = .idle
        }
    }

    // MARK: - Timers

    private mutating func handleTimerFired(
        _ kind: VirtualKeyboardTimerKind,
        nowNs: UInt64,
        effects: inout [VirtualKeyboardEffect]
    ) {
        switch kind {
        case .directionHold:
            guard case .direction(let heldKey, let dir, let startRow) = activePress else { return }
            performHoldJump(dir, startRow: startRow)
            activePress = .consumed(key: heldKey, pressedCell: nil)

        case .keyRepeat:
            switch activePress {
            case .repeatingChord(_, let baseMods, let logicalKey, let intervalMs, _):
                let chord = composeAndConsumeModifiers(baseModifiers: baseMods, key: logicalKey)
                effects.append(.emitChord(chord))
                effects.append(.scheduleTimer(.keyRepeat, fireAtNs: addMs(nowNs, intervalMs)))
            case .repeatingMedia(_, let mediaKey, let intervalMs, _):
                effects.append(.emitMedia(mediaKey))
                effects.append(.scheduleTimer(.keyRepeat, fireAtNs: addMs(nowNs, intervalMs)))
            default:
                break
            }

        case .closeHold:
            guard case .closePending = activePress else { return }
            activePress = .consumed(key: config.closeKey, pressedCell: nil)
            dockPosition = dockPosition.nextCycle
            effects.append(.flashHint("已移至\(dockPosition.displayLabel)"))
        }
    }

    // MARK: - Cell Activation & Cursor Motion

    private mutating func activateCurrentCell(nowNs: UInt64, effects: inout [VirtualKeyboardEffect]) {
        guard let page = currentPage, let cell = page.cell(row: cursorRow, col: cursorCol) else {
            return
        }
        let cellIdx = cursorRow * page.cols + cursorCol

        switch cell.kind {
        case .key(let logicalKey):
            let chord = composeAndConsumeModifiers(baseModifiers: [], key: logicalKey)
            effects.append(.emitChord(chord))
            activePress = .repeatingChord(
                key: config.confirmKey,
                baseModifiers: [],
                logicalKey: logicalKey,
                intervalMs: config.okRepeatIntervalMs,
                pressedCell: cellIdx
            )
            effects.append(.scheduleTimer(.keyRepeat, fireAtNs: addMs(nowNs, config.okRepeatDelayMs)))

        case .chord(let baseChord):
            if let logicalKey = baseChord.key {
                let chord = composeAndConsumeModifiers(baseModifiers: baseChord.modifiers, key: logicalKey)
                effects.append(.emitChord(chord))
                activePress = .repeatingChord(
                    key: config.confirmKey,
                    baseModifiers: baseChord.modifiers,
                    logicalKey: logicalKey,
                    intervalMs: config.okRepeatIntervalMs,
                    pressedCell: cellIdx
                )
                effects.append(.scheduleTimer(.keyRepeat, fireAtNs: addMs(nowNs, config.okRepeatDelayMs)))
            } else if !baseChord.modifiers.isEmpty {
                effects.append(.emitChord(baseChord))
                activePress = .consumed(key: config.confirmKey, pressedCell: cellIdx)
            }

        case .modifier(let mod):
            let current = modifierStates[mod] ?? .off
            let next = current.nextCycle
            if next == .off {
                modifierStates.removeValue(forKey: mod)
            } else {
                modifierStates[mod] = next
            }
            activePress = .consumed(key: config.confirmKey, pressedCell: cellIdx)

        case .media(let mediaKey):
            effects.append(.emitMedia(mediaKey))
            let repeatable: Bool = switch mediaKey {
            case .volumeUp, .volumeDown, .brightnessUp, .brightnessDown: true
            case .mute, .playPause, .nextTrack, .previousTrack: false
            }
            if repeatable {
                activePress = .repeatingMedia(
                    key: config.confirmKey,
                    mediaKey: mediaKey,
                    intervalMs: 110,
                    pressedCell: cellIdx
                )
                effects.append(.scheduleTimer(.keyRepeat, fireAtNs: addMs(nowNs, config.okRepeatDelayMs)))
            } else {
                activePress = .consumed(key: config.confirmKey, pressedCell: cellIdx)
            }

        case .systemAction(let sysAction):
            effects.append(.emitSystemAction(sysAction))
            activePress = .consumed(key: config.confirmKey, pressedCell: cellIdx)

        case .clearModifiers:
            let hadAny = !modifierStates.isEmpty
            modifierStates.removeAll()
            if hadAny {
                effects.append(.flashHint("已清空修饰键"))
            }
            activePress = .consumed(key: config.confirmKey, pressedCell: cellIdx)

        case .switchInputSource:
            effects.append(.switchInputSource)
            activePress = .consumed(key: config.confirmKey, pressedCell: cellIdx)

        case .cycleDockPosition:
            dockPosition = dockPosition.nextCycle
            effects.append(.flashHint("已移至\(dockPosition.displayLabel)"))
            activePress = .consumed(key: config.confirmKey, pressedCell: cellIdx)

        case .switchMonitor:
            if monitorCount > 1 {
                let nextIdx = (monitorIndex + 1) % monitorCount
                effects.append(.switchMonitor(nextIndex: nextIdx))
            } else {
                effects.append(.flashHint("当前仅 1 块屏幕"))
            }
            activePress = .consumed(key: config.confirmKey, pressedCell: cellIdx)

        case .dismiss:
            dismissLocked(effects: &effects)
        }
    }

    private mutating func stepCursor(_ dir: Direction2D) {
        guard let page = currentPage else { return }
        switch dir {
        case .left:
            cursorCol = (cursorCol - 1 + page.cols) % page.cols
        case .right:
            cursorCol = (cursorCol + 1) % page.cols
        case .up:
            cursorRow = (cursorRow - 1 + page.rows) % page.rows
        case .down:
            cursorRow = (cursorRow + 1) % page.rows
        }
    }

    /// Hold-accelerated jump invoked after the 0ms initial 1-cell step:
    /// - Horizontal: jumps an additional `cols/2 - 1` cells (total = exact half-row `cols/2` with wrap, zero bounce).
    /// - Vertical: snaps straight to top row (`↑`) or bottom modifier row (`↓`), keeping wrap if started at the edge.
    private mutating func performHoldJump(_ dir: Direction2D, startRow: Int) {
        guard let page = currentPage else { return }
        let extraHorizontal = max(0, (page.cols / 2) - 1)
        switch dir {
        case .right:
            cursorCol = (cursorCol + extraHorizontal) % page.cols
        case .left:
            cursorCol = ((cursorCol - extraHorizontal) % page.cols + page.cols) % page.cols
        case .down:
            if startRow == page.rows - 1 {
                cursorRow = 0
            } else {
                cursorRow = page.rows - 1
            }
        case .up:
            if startRow == 0 {
                cursorRow = page.rows - 1
            } else {
                cursorRow = 0
            }
        }
    }

    private mutating func cyclePage(step: Int, effects: inout [VirtualKeyboardEffect]) {
        guard !config.pages.isEmpty else { return }
        let count = config.pages.count
        pageIndex = ((pageIndex + step) % count + count) % count
        if let page = currentPage {
            cursorRow = max(0, min(cursorRow, page.rows - 1))
            cursorCol = max(0, min(cursorCol, page.cols - 1))
            effects.append(.flashHint(page.name))
        }
    }

    // MARK: - Modifier Composition & Cleanup

    /// Merges currently active left/right modifiers (in canonical order) with any intrinsic cell modifiers,
    /// then consumes all `.sticky` latches while keeping `.locked` latches intact.
    private mutating func composeAndConsumeModifiers(
        baseModifiers: [ModifierKey],
        key: KeyboardKey
    ) -> KeyChord {
        var combined: [ModifierKey] = []
        for mod in VirtualKeyboardConfig.canonicalModifierOrder {
            if let state = modifierStates[mod], state != .off {
                combined.append(mod)
            }
        }

        let userHasShift = combined.contains(.leftShift) || combined.contains(.rightShift)
        for baseMod in baseModifiers {
            if (baseMod == .leftShift || baseMod == .rightShift), userHasShift {
                continue
            }
            if !combined.contains(baseMod) {
                combined.append(baseMod)
            }
        }

        // Consume all sticky modifiers; locked modifiers remain active.
        for mod in Array(modifierStates.keys) where modifierStates[mod] == .sticky {
            modifierStates.removeValue(forKey: mod)
        }

        return KeyChord(modifiers: combined, key: key)
    }

    private mutating func dismissLocked(effects: inout [VirtualKeyboardEffect]) {
        cancelActivePressTimers(effects: &effects)
        activePress = .idle
        modifierStates.removeAll()
        isDone = true
        effects.append(.dismissed)
    }

    private mutating func cancelActivePressTimers(effects: inout [VirtualKeyboardEffect]) {
        switch activePress {
        case .direction:
            effects.append(.cancelTimer(.directionHold))
        case .repeatingChord, .repeatingMedia:
            effects.append(.cancelTimer(.keyRepeat))
        case .closePending:
            effects.append(.cancelTimer(.closeHold))
        case .idle, .consumed:
            break
        }
    }

    private var currentPage: VirtualKeyboardPageSpec? {
        guard pageIndex >= 0, pageIndex < config.pages.count else { return nil }
        return config.pages[pageIndex]
    }

    private func buildSnapshot() -> VirtualKeyboardSnapshot {
        let page = currentPage ?? VirtualKeyboardPageSpec(id: "empty", name: "", rows: 1, cols: 1, cells: [])
        let activeBadges: [VirtualKeyboardModifierBadge] = VirtualKeyboardConfig.canonicalModifierOrder.compactMap { mod in
            guard let state = modifierStates[mod], state != .off else { return nil }
            return VirtualKeyboardModifierBadge(modifier: mod, state: state)
        }
        let isShiftActive = (modifierStates[.leftShift] ?? .off) != .off || (modifierStates[.rightShift] ?? .off) != .off

        let pressedCell: Int? = switch activePress {
        case .repeatingChord(_, _, _, _, let idx): idx
        case .repeatingMedia(_, _, _, let idx): idx
        case .consumed(_, let idx): idx
        default: nil
        }

        return VirtualKeyboardSnapshot(
            pageIndex: pageIndex,
            pageName: page.name,
            pageNames: config.pages.map(\.name),
            rows: page.rows,
            cols: page.cols,
            cells: page.cells,
            cursorRow: cursorRow,
            cursorCol: cursorCol,
            modifierStates: modifierStates,
            activeModifiers: activeBadges,
            isShiftActive: isShiftActive,
            dockPosition: dockPosition,
            pressedCellIndex: pressedCell,
            monitorIndex: monitorIndex,
            monitorCount: monitorCount,
            isDone: isDone
        )
    }

    private static func direction(for key: KeyID) -> Direction2D? {
        switch key {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        default: return nil
        }
    }

    private func addMs(_ baseNs: UInt64, _ ms: Int) -> UInt64 {
        let deltaNs = UInt64(max(0, ms)) * 1_000_000
        let (result, overflow) = baseNs.addingReportingOverflow(deltaNs)
        return overflow ? UInt64.max : result
    }
}
