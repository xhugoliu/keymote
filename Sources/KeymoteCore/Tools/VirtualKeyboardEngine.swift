import Foundation

/// Screen-edge dock alignment for the floating non-activating Virtual Keyboard panel
/// (cycles clockwise-style: bottom -> top -> left -> right -> bottom).
public enum VirtualKeyboardDockPosition: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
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
        case .bottom: return L10n.tr("vk.dock.bottom")
        case .top: return L10n.tr("vk.dock.top")
        case .left: return L10n.tr("vk.dock.left")
        case .right: return L10n.tr("vk.dock.right")
        }
    }

    public var shortBadge: String {
        switch self {
        case .bottom: return L10n.tr("vk.dock.short.bottom")
        case .top: return L10n.tr("vk.dock.short.top")
        case .left: return L10n.tr("vk.dock.short.left")
        case .right: return L10n.tr("vk.dock.short.right")
        }
    }
}

/// Language-independent localization resolver for built-in Virtual Keyboard page names and keycap labels.
/// Built-in presets store canonical English labels so `ProfilePatchEncoder` stays deterministic across languages;
/// custom user overrides in `config.jsonc` always pass through verbatim.
public enum VirtualKeyboardLocalization {
    private static let canonicalPageInfo: [String: (canonical: String, l10nKey: String)] = [
        "input": ("Type", "vk.page.input"),
        "nav": ("Nav", "vk.page.nav"),
        "symbols": ("Sym", "vk.page.symbols"),
        "keypad": ("Num", "vk.page.keypad"),
        "system": ("Sys", "vk.page.system"),
    ]

    private static let canonicalCellLabelKeys: [String: String] = [
        "Clr": "vk.cell.clearModifiers",
        "All": "vk.cell.selectAll",
        "Copy": "vk.cell.copy",
        "Paste": "vk.cell.paste",
        "Cut": "vk.cell.cut",
        "Undo": "vk.cell.undo",
        "Redo": "vk.cell.redo",
        "Find": "vk.cell.find",
        "Save": "vk.cell.save",
        "Spot": "vk.cell.spotlight",
        "Clip": "vk.cell.clipboard",
        "IME": "vk.cell.switchIME",
        "MC": "vk.cell.missionControl",
        "Desk": "vk.cell.showDesktop",
        "Win": "vk.cell.appExpose",
        "Apps": "vk.cell.launchpad",
        "Lock": "vk.cell.lockScreen",
        "Shot": "vk.cell.shotToolbar",
        "Area": "vk.cell.shotArea",
        "WShot": "vk.cell.shotWindow",
        "Full": "vk.cell.shotFull",
        "Kill": "vk.cell.forceQuit",
        "Vol-": "vk.cell.volDown",
        "Mute": "vk.cell.mute",
        "Vol+": "vk.cell.volUp",
        "Dock": "vk.cell.dock",
        "Disp": "vk.cell.display",
        "Prev": "vk.cell.prevTrack",
        "Play": "vk.cell.playPause",
        "Next": "vk.cell.nextTrack",
        "Exit": "vk.cell.exit",
    ]

    public static func displayPageName(id: String, rawName: String) -> String {
        if let info = canonicalPageInfo[id], rawName == info.canonical {
            return L10n.tr(info.l10nKey)
        }
        return rawName
    }

    /// Maps a localized built-in page display name back to its canonical English storage value
    /// so editing built-in page names in non-English UIs does not produce spurious JSON diffs.
    public static func canonicalPageNameIfMatchingDefault(id: String, displayInput: String) -> String {
        if let info = canonicalPageInfo[id], displayInput == L10n.tr(info.l10nKey) {
            return info.canonical
        }
        return displayInput
    }

    /// Maps a localized built-in cell label back to its canonical English storage key when unchanged.
    public static func canonicalCellLabelIfMatchingDefault(_ displayInput: String, kind: VirtualKeyboardKeyKind) -> String {
        if case .control(.modifier(let mod)) = kind, displayInput == mod.shortSymbol {
            return mod.canonicalSymbol
        }
        if case .action(.input(.keyChord(let chord)), _) = kind,
           chord.modifiers.isEmpty {
            return displayInput
        }
        for (canonical, l10nKey) in canonicalCellLabelKeys {
            if L10n.tr(l10nKey) == displayInput {
                return canonical
            }
        }
        return displayInput
    }

    public static func displayBuiltinCellLabel(_ rawLabel: String, kind: VirtualKeyboardKeyKind) -> String {
        if case .control(.modifier(let mod)) = kind, rawLabel == mod.canonicalSymbol {
            return mod.shortSymbol
        }
        // Only localize canonical labels on non-alphanumeric controls, shortcuts, OS/media/sequence cells
        // (never touch raw Keypad `Clr` which is an ANSI `.keyChord(.keypadClear)` keycap).
        if case .action(.input(.keyChord(let chord)), _) = kind,
           chord.modifiers.isEmpty {
            return rawLabel
        }
        if let key = canonicalCellLabelKeys[rawLabel] {
            return L10n.tr(key)
        }
        return rawLabel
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
        case .sticky: return L10n.tr("vk.latch.sticky")
        case .locked: return L10n.tr("vk.latch.locked")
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

/// Tool-private controls specific to the Virtual Keyboard UI & modifier latch state.
/// Intentionally decoupled from global user-configurable `Action` so tool-internal
/// mechanics are never mixed into general action pickers or layer bindings.
public enum VirtualKeyboardControl: Codable, Equatable, Hashable, Sendable {
    /// Intentional empty layout spacer (rendered blank and automatically skipped by D-pad navigation).
    case empty
    /// Independent left/right modifier latch (`off -> sticky -> locked -> off`).
    case modifier(ModifierKey)
    /// Clears all sticky and locked modifiers at once.
    case clearModifiers
    /// Cycles floating dock alignment across bottom -> top -> left -> right.
    case cycleDockPosition
    /// Moves floating keyboard to the next online display when multi-monitor is active.
    case switchMonitor
    /// Closes the Virtual Keyboard tool.
    case dismiss
}

/// Semantic behavior of a single keycap inside a Virtual Keyboard orthographic grid:
/// either dispatches a global reusable `Action` (shared 1-to-1 with physical remote layers),
/// or invokes a Virtual-Keyboard-private `VirtualKeyboardControl`.
public enum VirtualKeyboardKeyKind: Codable, Equatable, Hashable, Sendable {
    /// Global reusable action (keyboard/mouse/media input, native OS API, multi-step macro, or engine action).
    /// When `absorbsModifiers` is true and the action is `.input(.keyChord)`, currently active OSK sticky/locked
    /// modifiers are merged into the chord before dispatch.
    case action(Action, absorbsModifiers: Bool = true)
    /// Tool-private UI / latch control (never part of global `Action`).
    case control(VirtualKeyboardControl)
}

/// One cell in a Virtual Keyboard orthographic page.
/// Supports optional Chinese-IME display overrides (e.g. `[]` -> `【】`, `,` -> `，`) for live conditional rendering.
public struct VirtualKeyboardCell: Codable, Equatable, Hashable, Sendable {
    public let label: String
    public let shiftedLabel: String?
    public let chineseLabel: String?
    public let chineseShiftedLabel: String?
    public let kind: VirtualKeyboardKeyKind

    public init(
        label: String,
        shiftedLabel: String? = nil,
        chineseLabel: String? = nil,
        chineseShiftedLabel: String? = nil,
        kind: VirtualKeyboardKeyKind
    ) {
        self.label = label
        self.shiftedLabel = shiftedLabel
        self.chineseLabel = chineseLabel
        self.chineseShiftedLabel = chineseShiftedLabel
        self.kind = kind
    }

    public func displayLabel(shiftActive: Bool, chineseMode: Bool = false) -> String {
        if shiftActive {
            if chineseMode, let chineseShiftedLabel {
                return chineseShiftedLabel
            }
            if let shiftedLabel {
                return shiftedLabel
            }
        }
        if chineseMode, let chineseLabel {
            return chineseLabel
        }
        return VirtualKeyboardLocalization.displayBuiltinCellLabel(label, kind: kind)
    }

    public func secondaryHintLabel(shiftActive: Bool, chineseMode: Bool = false) -> String? {
        guard !shiftActive else { return nil }
        let shifted = chineseMode ? (chineseShiftedLabel ?? shiftedLabel) : shiftedLabel
        guard let shifted else { return nil }
        let primary = displayLabel(shiftActive: false, chineseMode: chineseMode)
        guard shifted != primary && shifted != label.uppercased() else { return nil }
        return shifted
    }

    public static let empty = VirtualKeyboardCell(label: "", kind: .control(.empty))

    public var isEmpty: Bool {
        kind == .control(.empty)
    }

    public static func action(
        _ label: String,
        _ action: Action,
        absorbsModifiers: Bool = true
    ) -> VirtualKeyboardCell {
        VirtualKeyboardCell(label: label, kind: .action(action, absorbsModifiers: absorbsModifiers))
    }

    public static func control(_ label: String, _ control: VirtualKeyboardControl) -> VirtualKeyboardCell {
        VirtualKeyboardCell(label: label, kind: .control(control))
    }

    public static func letter(_ lower: String, key: KeyboardKey) -> VirtualKeyboardCell {
        VirtualKeyboardCell(
            label: lower,
            shiftedLabel: lower.uppercased(),
            kind: .action(.input(.keyChord(KeyChord(key: key))), absorbsModifiers: true)
        )
    }

    public static func ansi(
        _ label: String,
        shifted: String? = nil,
        chinese: String? = nil,
        chineseShifted: String? = nil,
        key: KeyboardKey
    ) -> VirtualKeyboardCell {
        VirtualKeyboardCell(
            label: label,
            shiftedLabel: shifted,
            chineseLabel: chinese,
            chineseShiftedLabel: chineseShifted,
            kind: .action(.input(.keyChord(KeyChord(key: key))), absorbsModifiers: true)
        )
    }

    public static func shiftedSymbol(
        _ label: String,
        chinese: String? = nil,
        baseKey: KeyboardKey
    ) -> VirtualKeyboardCell {
        VirtualKeyboardCell(
            label: label,
            shiftedLabel: label,
            chineseLabel: chinese,
            chineseShiftedLabel: chinese,
            kind: .action(.input(.keyChord(KeyChord(modifiers: [.leftShift], key: baseKey))), absorbsModifiers: true)
        )
    }

    public static func modifier(_ mod: ModifierKey) -> VirtualKeyboardCell {
        VirtualKeyboardCell(label: mod.canonicalSymbol, kind: .control(.modifier(mod)))
    }

    public static func shortcut(_ label: String, modifiers: [ModifierKey], key: KeyboardKey) -> VirtualKeyboardCell {
        VirtualKeyboardCell(
            label: label,
            kind: .action(.input(.keyChord(KeyChord(modifiers: modifiers, key: key))), absorbsModifiers: true)
        )
    }

    /// Emits an opening & closing symbol pair and moves the text cursor left into the center (p31n style).
    public static func pair(
        _ label: String,
        chinese: String? = nil,
        open: KeyChord,
        close: KeyChord
    ) -> VirtualKeyboardCell {
        VirtualKeyboardCell(
            label: label,
            chineseLabel: chinese,
            chineseShiftedLabel: chinese,
            kind: .action(
                .macro(.chordSequence([open, close, KeyChord(key: .leftArrow)], stepDelayMs: 16, label: label)),
                absorbsModifiers: false
            )
        )
    }

    public static func sequence(_ label: String, chords: [KeyChord], stepDelayMs: Int = 16) -> VirtualKeyboardCell {
        VirtualKeyboardCell(
            label: label,
            kind: .action(
                .macro(.chordSequence(chords, stepDelayMs: stepDelayMs, label: label)),
                absorbsModifiers: false
            )
        )
    }

    public static func media(_ label: String, key: MediaKey) -> VirtualKeyboardCell {
        VirtualKeyboardCell(
            label: label,
            kind: .action(.input(.mediaKey(key)), absorbsModifiers: false)
        )
    }

    public static func os(_ label: String, action: OSAction) -> VirtualKeyboardCell {
        VirtualKeyboardCell(
            label: label,
            kind: .action(.os(action), absorbsModifiers: false)
        )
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
    public var name: String?
    public var icon: String?
    public var pages: [VirtualKeyboardPageSpec]
    public var initialRow: Int
    public var initialCol: Int
    public var initialDockPosition: VirtualKeyboardDockPosition

    // Timing thresholds (ms)
    public var directionHoldJumpMs: Int
    public var okRepeatDelayMs: Int
    public var okRepeatIntervalMs: Int
    public var physicalHoldMs: Int
    public var closeHoldDockMs: Int

    // Physical RC003 shortcut bindings inside the tool
    public var closeKey: KeyID
    public var confirmKey: KeyID
    public var backspaceKey: KeyID
    public var spaceKey: KeyID
    public var returnKey: KeyID
    public var prevPageKey: KeyID
    public var nextPageKey: KeyID

    // Left modifier quick-latch holds on Back / Home / Vol+ / Vol- (aligned 1-to-1 with p31n left modifier bar)
    public var backHoldModifier: ModifierKey
    public var homeHoldModifier: ModifierKey
    public var prevPageHoldModifier: ModifierKey
    public var nextPageHoldModifier: ModifierKey

    public var displayName: String {
        if let custom = name?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return ToolID.virtualKeyboard.displayName
    }

    public var resolvedIcon: String {
        if let custom = icon?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return KeymoteIconCatalog.defaultToolIcon(for: .virtualKeyboard)
    }

    public init(
        name: String? = nil,
        icon: String? = nil,
        pages: [VirtualKeyboardPageSpec],
        initialRow: Int = 2,
        initialCol: Int = 4,
        initialDockPosition: VirtualKeyboardDockPosition = .bottom,
        directionHoldJumpMs: Int = 200,
        okRepeatDelayMs: Int = 260,
        okRepeatIntervalMs: Int = 75,
        physicalHoldMs: Int = 220,
        closeHoldDockMs: Int = 240,
        closeKey: KeyID = .tv,
        confirmKey: KeyID = .ok,
        backspaceKey: KeyID = .back,
        spaceKey: KeyID = .home,
        returnKey: KeyID = .menu,
        prevPageKey: KeyID = .volUp,
        nextPageKey: KeyID = .volDown,
        backHoldModifier: ModifierKey = .leftOption,
        homeHoldModifier: ModifierKey = .leftCommand,
        prevPageHoldModifier: ModifierKey = .leftShift,
        nextPageHoldModifier: ModifierKey = .leftControl
    ) {
        self.name = name
        self.icon = icon
        self.pages = pages
        self.initialRow = initialRow
        self.initialCol = initialCol
        self.initialDockPosition = initialDockPosition
        self.directionHoldJumpMs = max(1, directionHoldJumpMs)
        self.okRepeatDelayMs = max(1, okRepeatDelayMs)
        self.okRepeatIntervalMs = max(1, okRepeatIntervalMs)
        self.physicalHoldMs = max(1, physicalHoldMs)
        self.closeHoldDockMs = max(1, closeHoldDockMs)
        self.closeKey = closeKey
        self.confirmKey = confirmKey
        self.backspaceKey = backspaceKey
        self.spaceKey = spaceKey
        self.returnKey = returnKey
        self.prevPageKey = prevPageKey
        self.nextPageKey = nextPageKey
        self.backHoldModifier = backHoldModifier
        self.homeHoldModifier = homeHoldModifier
        self.prevPageHoldModifier = prevPageHoldModifier
        self.nextPageHoldModifier = nextPageHoldModifier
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
        .control("Clr", .clearModifiers),
        .modifier(.rightControl),
        .modifier(.rightShift),
        .modifier(.rightCommand),
        .modifier(.rightOption),
    ]

    /// Default RC003 10×5 uniform orthographic layout across 5 focused pages (`Type / Nav / Sym / Num / Sys`):
    /// Canonical English labels are stored in the value model and dynamically localized at display time.
    public static func rc003Default() -> VirtualKeyboardConfig {
        let e = VirtualKeyboardCell.empty

        let inputPage = VirtualKeyboardPageSpec(
            id: "input",
            name: "Type",
            rows: 5,
            cols: 10,
            cells: [
                // Row 0: 1 2 3 4 5 6 7 8 9 0 (standard top-row digits for Pinyin candidates & Cmd+1..9)
                .ansi("1", shifted: "!", chineseShifted: "！", key: .digit1),
                .ansi("2", shifted: "@", key: .digit2),
                .ansi("3", shifted: "#", key: .digit3),
                .ansi("4", shifted: "$", chineseShifted: "¥", key: .digit4),
                .ansi("5", shifted: "%", key: .digit5),
                .ansi("6", shifted: "^", chineseShifted: "……", key: .digit6),
                .ansi("7", shifted: "&", key: .digit7),
                .ansi("8", shifted: "*", key: .digit8),
                .ansi("9", shifted: "(", chineseShifted: "（", key: .digit9),
                .ansi("0", shifted: ")", chineseShifted: "）", key: .digit0),
                // Row 1: Q W E R T | Y U I O P
                .letter("q", key: .q), .letter("w", key: .w), .letter("e", key: .e), .letter("r", key: .r), .letter("t", key: .t),
                .letter("y", key: .y), .letter("u", key: .u), .letter("i", key: .i), .letter("o", key: .o), .letter("p", key: .p),
                // Row 2: A S D F G | H J K L ;
                .letter("a", key: .a), .letter("s", key: .s), .letter("d", key: .d), .letter("f", key: .f), .letter("g", key: .g),
                .letter("h", key: .h), .letter("j", key: .j), .letter("k", key: .k), .letter("l", key: .l),
                .ansi(";", shifted: ":", chinese: "；", chineseShifted: "：", key: .semicolon),
                // Row 3: Z X C V B | N M , . /
                .letter("z", key: .z), .letter("x", key: .x), .letter("c", key: .c), .letter("v", key: .v), .letter("b", key: .b),
                .letter("n", key: .n), .letter("m", key: .m),
                .ansi(",", shifted: "<", chinese: "，", chineseShifted: "《", key: .comma),
                .ansi(".", shifted: ">", chinese: "。", chineseShifted: "》", key: .period),
                .ansi("/", shifted: "?", chineseShifted: "？", key: .slash),
            ] + sharedModifierRow
        )

        let symbolsPage = VirtualKeyboardPageSpec(
            id: "symbols",
            name: "Sym",
            rows: 5,
            cols: 10,
            cells: [
                // Row 0: ! @ # $ % ^ & * - _
                .shiftedSymbol("!", chinese: "！", baseKey: .digit1),
                .shiftedSymbol("@", baseKey: .digit2),
                .shiftedSymbol("#", baseKey: .digit3),
                .shiftedSymbol("$", chinese: "¥", baseKey: .digit4),
                .shiftedSymbol("%", baseKey: .digit5),
                .shiftedSymbol("^", chinese: "……", baseKey: .digit6),
                .shiftedSymbol("&", baseKey: .digit7),
                .shiftedSymbol("*", baseKey: .digit8),
                .ansi("-", key: .minus),
                .shiftedSymbol("_", chinese: "——", baseKey: .minus),
                // Row 1: ( ) [ ] { } < > = +
                .shiftedSymbol("(", chinese: "（", baseKey: .digit9),
                .shiftedSymbol(")", chinese: "）", baseKey: .digit0),
                .ansi("[", chinese: "【", key: .leftBracket),
                .ansi("]", chinese: "】", key: .rightBracket),
                .shiftedSymbol("{", baseKey: .leftBracket),
                .shiftedSymbol("}", baseKey: .rightBracket),
                .shiftedSymbol("<", chinese: "《", baseKey: .comma),
                .shiftedSymbol(">", chinese: "》", baseKey: .period),
                .ansi("=", key: .equal),
                .shiftedSymbol("+", baseKey: .equal),
                // Row 2: ` ~ \ | ' " ; : / ?
                .ansi("`", chinese: "·", key: .grave),
                .shiftedSymbol("~", chinese: "～", baseKey: .grave),
                .ansi("\\", chinese: "、", key: .backslash),
                .shiftedSymbol("|", baseKey: .backslash),
                .ansi("'", chinese: "‘", key: .quote),
                .shiftedSymbol("\"", chinese: "“", baseKey: .quote),
                .ansi(";", chinese: "；", key: .semicolon),
                .shiftedSymbol(":", chinese: "：", baseKey: .semicolon),
                .ansi("/", key: .slash),
                .shiftedSymbol("?", chinese: "？", baseKey: .slash),
                // Row 3: Paired auto-center macros (types both halves + moves cursor left into center)
                .pair("()", chinese: "（）", open: KeyChord(modifiers: [.leftShift], key: .digit9), close: KeyChord(modifiers: [.leftShift], key: .digit0)),
                .pair("[]", chinese: "【】", open: KeyChord(key: .leftBracket), close: KeyChord(key: .rightBracket)),
                .pair("{}", open: KeyChord(modifiers: [.leftShift], key: .leftBracket), close: KeyChord(modifiers: [.leftShift], key: .rightBracket)),
                .pair("<>", chinese: "《》", open: KeyChord(modifiers: [.leftShift], key: .comma), close: KeyChord(modifiers: [.leftShift], key: .period)),
                e,
                .pair("\"\"", chinese: "“”", open: KeyChord(modifiers: [.leftShift], key: .quote), close: KeyChord(modifiers: [.leftShift], key: .quote)),
                .pair("''", chinese: "‘’", open: KeyChord(key: .quote), close: KeyChord(key: .quote)),
                .pair("``", chinese: "··", open: KeyChord(key: .grave), close: KeyChord(key: .grave)),
                e, e,
            ] + sharedModifierRow
        )

        let keypadPage = VirtualKeyboardPageSpec(
            id: "keypad",
            name: "Num",
            rows: 5,
            cols: 10,
            cells: [
                // Row 0:         Clr  =  [ ] [ ]  ⌤
                e, e, e,
                .ansi("Clr", key: .keypadClear), .ansi("=", key: .keypadEquals), e, e, .ansi("⌤", key: .keypadEnter),
                e, e,
                // Row 1:          +   7   8   9   *   (p31n fn3_layer topology using real kVK_ANSI_Keypad*)
                e, e, e,
                .ansi("+", key: .keypadPlus), .ansi("7", key: .keypad7), .ansi("8", key: .keypad8), .ansi("9", key: .keypad9), .ansi("*", key: .keypadMultiply),
                e, e,
                // Row 2:          -   4   5   6   /
                e, e, e,
                .ansi("-", key: .keypadMinus), .ansi("4", key: .keypad4), .ansi("5", key: .keypad5), .ansi("6", key: .keypad6), .ansi("/", key: .keypadDivide),
                e, e,
                // Row 3:          0   1   2   3   .
                e, e, e,
                .ansi("0", key: .keypad0), .ansi("1", key: .keypad1), .ansi("2", key: .keypad2), .ansi("3", key: .keypad3), .ansi(".", key: .keypadDecimal),
                e, e,
            ] + sharedModifierRow
        )

        let navEditPage = VirtualKeyboardPageSpec(
            id: "nav",
            name: "Nav",
            rows: 5,
            cols: 10,
            cells: [
                // Row 0: Esc  [ ]  PgUp [ ]  Del  [ ]  All  Copy Paste Cut
                .ansi("Esc", key: .escape), e, .ansi("PgUp", key: .pageUp), e, .ansi("Del", key: .forwardDelete),
                e,
                .shortcut("All", modifiers: [.leftCommand], key: .a),
                .shortcut("Copy", modifiers: [.leftCommand], key: .c),
                .shortcut("Paste", modifiers: [.leftCommand], key: .v),
                .shortcut("Cut", modifiers: [.leftCommand], key: .x),
                // Row 1:  `   Home PgDn End  ⌫   [ ]  Undo Redo Find Save
                .ansi("`", shifted: "~", key: .grave),
                .ansi("Home", key: .home),
                .ansi("PgDn", key: .pageDown),
                .ansi("End", key: .end),
                .ansi("⌫", key: .delete),
                e,
                .shortcut("Undo", modifiers: [.leftCommand], key: .z),
                .shortcut("Redo", modifiers: [.leftShift, .leftCommand], key: .z),
                .shortcut("Find", modifiers: [.leftCommand], key: .f),
                .shortcut("Save", modifiers: [.leftCommand], key: .s),
                // Row 2: Tab  [ ]   ↑   [ ]  ↩   [ ]  Spot Clip IME  [ ]
                .ansi("Tab", key: .tab), e, .ansi("↑", key: .upArrow), e, .ansi("↩", key: .return),
                e,
                .shortcut("Spot", modifiers: [.leftCommand], key: .space),
                .shortcut("Clip", modifiers: [.leftCommand], key: .semicolon),
                .os("IME", action: .switchInputSource),
                e,
                // Row 3: Space ←    ↓    →  Space [ ]  [ ]  [ ]  [ ]  [ ]
                .ansi("Space", key: .space),
                .ansi("←", key: .leftArrow),
                .ansi("↓", key: .downArrow),
                .ansi("→", key: .rightArrow),
                .ansi("Space", key: .space),
                e, e, e, e, e,
            ] + sharedModifierRow
        )

        let systemPage = VirtualKeyboardPageSpec(
            id: "system",
            name: "Sys",
            rows: 5,
            cols: 10,
            cells: [
                // Row 0: F1   F2   F3   F4   F5  | MC   Desk Win  Apps Lock
                .ansi("F1", key: .f1), .ansi("F2", key: .f2), .ansi("F3", key: .f3), .ansi("F4", key: .f4), .ansi("F5", key: .f5),
                .os("MC", action: .missionControl),
                .os("Desk", action: .showDesktop),
                .os("Win", action: .appExpose),
                .os("Apps", action: .launchpad),
                .shortcut("Lock", modifiers: [.leftControl, .leftCommand], key: .q),
                // Row 1: F6   F7   F8   F9   F10 | Shot Area WShot Full Kill
                .ansi("F6", key: .f6), .ansi("F7", key: .f7), .ansi("F8", key: .f8), .ansi("F9", key: .f9), .ansi("F10", key: .f10),
                .os("Shot", action: .screenshotToolbar),
                .shortcut("Area", modifiers: [.leftShift, .leftCommand], key: .digit4),
                .sequence("WShot", chords: [
                    KeyChord(modifiers: [.leftShift, .leftCommand], key: .digit4),
                    KeyChord(key: .space),
                ], stepDelayMs: 100),
                .shortcut("Full", modifiers: [.leftShift, .leftCommand], key: .digit3),
                .shortcut("Kill", modifiers: [.leftOption, .leftCommand], key: .escape),
                // Row 2: F11  F12  F13  F14  F15 | Vol- Mute Vol+ Dock Disp
                .ansi("F11", key: .f11), .ansi("F12", key: .f12), .ansi("F13", key: .f13), .ansi("F14", key: .f14), .ansi("F15", key: .f15),
                .media("Vol-", key: .volumeDown), .media("Mute", key: .mute), .media("Vol+", key: .volumeUp),
                .control("Dock", .cycleDockPosition),
                .control("Disp", .switchMonitor),
                // Row 3: F16  F17  F18  F19  F20 | Prev Play Next IME  Exit
                .ansi("F16", key: .f16), .ansi("F17", key: .f17), .ansi("F18", key: .f18), .ansi("F19", key: .f19), .ansi("F20", key: .f20),
                .media("Prev", key: .previousTrack), .media("Play", key: .playPause), .media("Next", key: .nextTrack),
                .os("IME", action: .switchInputSource),
                .control("Exit", .dismiss),
            ] + sharedModifierRow
        )

        return VirtualKeyboardConfig(
            pages: [inputPage, navEditPage, symbolsPage, keypadPage, systemPage],
            initialRow: 2,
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
            holdMode: HUDHoldMode? = nil,
            holdMs: Int? = nil
        ) {
            slots[key] = HUDKeySlotSummary(
                key: key,
                primaryLabel: primary,
                secondaryLabel: hold.map { L10n.tr("behavior.secondaryHold", $0) },
                tapLabel: tap,
                doubleTapLabel: doubleTap,
                holdLabel: hold,
                holdMode: holdMode,
                holdMs: holdMs,
                isPressed: false
            )
        }

        setSlot(.up, primary: L10n.tr("vk.ref.upPrimary"), tap: L10n.tr("vk.ref.upTap"), hold: L10n.tr("vk.ref.upHold"), holdMode: .trigger, holdMs: directionHoldJumpMs)
        setSlot(.down, primary: L10n.tr("vk.ref.downPrimary"), tap: L10n.tr("vk.ref.downTap"), hold: L10n.tr("vk.ref.downHold"), holdMode: .trigger, holdMs: directionHoldJumpMs)
        setSlot(.left, primary: L10n.tr("vk.ref.leftPrimary"), tap: L10n.tr("vk.ref.leftTap"), hold: L10n.tr("vk.ref.leftHold"), holdMode: .trigger, holdMs: directionHoldJumpMs)
        setSlot(.right, primary: L10n.tr("vk.ref.rightPrimary"), tap: L10n.tr("vk.ref.rightTap"), hold: L10n.tr("vk.ref.rightHold"), holdMode: .trigger, holdMs: directionHoldJumpMs)
        setSlot(confirmKey, primary: L10n.tr("vk.ref.confirmPrimary"), tap: L10n.tr("vk.ref.confirmTap"), hold: L10n.tr("vk.ref.confirmHold"), holdMode: .repeat, holdMs: okRepeatDelayMs)
        setSlot(backspaceKey, primary: L10n.tr("vk.ref.backspacePrimary", backHoldModifier.compactSymbol), tap: L10n.tr("vk.ref.backspaceTap"), hold: L10n.tr("vk.ref.modLatchHold", backHoldModifier.compactSymbol), holdMode: .trigger, holdMs: physicalHoldMs)
        setSlot(spaceKey, primary: L10n.tr("vk.ref.spacePrimary", homeHoldModifier.compactSymbol), tap: L10n.tr("vk.ref.spaceTap"), hold: L10n.tr("vk.ref.modLatchHold", homeHoldModifier.compactSymbol), holdMode: .trigger, holdMs: physicalHoldMs)
        setSlot(returnKey, primary: L10n.tr("vk.ref.returnPrimary"), tap: L10n.tr("vk.ref.returnTap"), hold: L10n.tr("vk.ref.returnHold"), holdMode: .trigger, holdMs: physicalHoldMs)
        setSlot(prevPageKey, primary: L10n.tr("vk.ref.prevPagePrimary", prevPageHoldModifier.compactSymbol), tap: L10n.tr("vk.ref.prevPageTap"), hold: L10n.tr("vk.ref.modLatchHold", prevPageHoldModifier.compactSymbol), holdMode: .trigger, holdMs: physicalHoldMs)
        setSlot(nextPageKey, primary: L10n.tr("vk.ref.nextPagePrimary", nextPageHoldModifier.compactSymbol), tap: L10n.tr("vk.ref.nextPageTap"), hold: L10n.tr("vk.ref.modLatchHold", nextPageHoldModifier.compactSymbol), holdMode: .trigger, holdMs: physicalHoldMs)
        setSlot(closeKey, primary: L10n.tr("vk.ref.closePrimary"), tap: L10n.tr("vk.ref.closeTap"), hold: L10n.tr("vk.ref.closeHold"), holdMode: .trigger, holdMs: closeHoldDockMs)

        return HUDToolReference(
            id: .virtualKeyboard,
            name: displayName,
            symbolName: resolvedIcon,
            accentHex: nil,
            subtitle: L10n.tr("vk.ref.subtitle"),
            keySummaries: slots
        )
    }
}

/// Structured transient hint emitted by `VirtualKeyboardEngine` so UI layers decide display/suppression
/// without matching localized display text.
public enum VirtualKeyboardHint: Equatable, Hashable, Sendable {
    case pageChanged(id: String, name: String)
    case modifierChanged(ModifierKey, ModifierLatchState)
    case modifiersCleared
    case dockMoved(VirtualKeyboardDockPosition)
    case singleMonitorOnly

    /// High-frequency hints whose visual state already updates in-place on the keyboard panel.
    public var isRedundantWithInPlaceUI: Bool {
        switch self {
        case .pageChanged, .modifierChanged, .modifiersCleared, .dockMoved:
            return true
        case .singleMonitorOnly:
            return false
        }
    }

    public var localizedText: String {
        switch self {
        case .pageChanged(let id, let name):
            return VirtualKeyboardLocalization.displayPageName(id: id, rawName: name)
        case .modifierChanged(let mod, let state):
            let stateKey: String = switch state {
            case .sticky: "vk.latch.sticky"
            case .locked: "vk.latch.locked"
            case .off: "vk.latch.off"
            }
            return L10n.tr("vk.hint.modChanged", mod.shortSymbol, L10n.tr(stateKey))
        case .modifiersCleared:
            return L10n.tr("vk.hint.modifiersCleared")
        case .dockMoved(let pos):
            return L10n.tr("vk.hint.dockMoved", pos.displayLabel)
        case .singleMonitorOnly:
            return L10n.tr("vk.hint.singleMonitor")
        }
    }
}

public enum VirtualKeyboardTimerKind: String, CaseIterable, Hashable, Sendable {
    case directionHold
    case keyRepeat
    case physicalHold
}

public enum VirtualKeyboardInput: Equatable, Sendable {
    case keyEdge(PhysicalKeyEdge)
    case timerFired(VirtualKeyboardTimerKind, atNs: UInt64)
    case cancel
}

public enum VirtualKeyboardEffect: Equatable, Sendable {
    /// Unified dispatch of any global `Action` (`InputAction`, `OSAction`, `MacroAction`, or `EngineAction`).
    case performAction(Action)
    case switchMonitor(nextIndex: Int)
    case scheduleTimer(VirtualKeyboardTimerKind, fireAtNs: UInt64)
    case cancelTimer(VirtualKeyboardTimerKind)
    case flashHint(VirtualKeyboardHint)
    case dismissed
}

/// Immutable read-only UI projection emitted by `VirtualKeyboardEngine`.
public struct VirtualKeyboardSnapshot: Equatable, Sendable {
    public let pageIndex: Int
    public let pageID: String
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
        pageID: String = "",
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
        self.pageID = pageID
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
    private enum PhysicalTapAction: Equatable, Sendable {
        case chord(KeyboardKey)
        case cyclePage(step: Int)
        case dismiss
    }

    private enum PhysicalHoldAction: Equatable, Sendable {
        case toggleModifier(ModifierKey)
        case performAction(Action)
        case cycleDockPosition
    }

    private enum ActivePress: Equatable, Sendable {
        case idle
        case direction(key: KeyID, dir: Direction2D, startRow: Int, startCol: Int)
        case repeatingChord(key: KeyID, baseModifiers: [ModifierKey], logicalKey: KeyboardKey, absorbsModifiers: Bool, intervalMs: Int, pressedCell: Int?)
        case repeatingMedia(key: KeyID, mediaKey: MediaKey, intervalMs: Int, pressedCell: Int?)
        case physicalPending(key: KeyID, tap: PhysicalTapAction, hold: PhysicalHoldAction)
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
            self.snapCursorToNavigableIfNeeded()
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
            activePress = .physicalPending(key: key, tap: .dismiss, hold: .cycleDockPosition)
            effects.append(.scheduleTimer(.physicalHold, fireAtNs: addMs(nowNs, config.closeHoldDockMs)))
            return
        }

        // 2. D-Pad directional navigation: 0ms 1-step (auto-skipping empty spacers) + hold jump/snap
        if let dir = Self.direction(for: key) {
            let startRow = cursorRow
            let startCol = cursorCol
            stepCursor(dir)
            activePress = .direction(key: key, dir: dir, startRow: startRow, startCol: startCol)
            effects.append(.scheduleTimer(.directionHold, fireAtNs: addMs(nowNs, config.directionHoldJumpMs)))
            return
        }

        // 3. Page switching (`Vol+` / `Vol-`): short tap cycles pages; hold toggles left Shift / left Control latch
        if key == config.prevPageKey {
            activePress = .physicalPending(
                key: key,
                tap: .cyclePage(step: -1),
                hold: .toggleModifier(config.prevPageHoldModifier)
            )
            effects.append(.scheduleTimer(.physicalHold, fireAtNs: addMs(nowNs, config.physicalHoldMs)))
            return
        }
        if key == config.nextPageKey {
            activePress = .physicalPending(
                key: key,
                tap: .cyclePage(step: 1),
                hold: .toggleModifier(config.nextPageHoldModifier)
            )
            effects.append(.scheduleTimer(.physicalHold, fireAtNs: addMs(nowNs, config.physicalHoldMs)))
            return
        }

        // 4. Physical Backspace (`Back`): short tap deletes (inherits modifiers); hold toggles left Option latch
        if key == config.backspaceKey {
            activePress = .physicalPending(
                key: key,
                tap: .chord(.delete),
                hold: .toggleModifier(config.backHoldModifier)
            )
            effects.append(.scheduleTimer(.physicalHold, fireAtNs: addMs(nowNs, config.physicalHoldMs)))
            return
        }

        // 5. Physical Space (`Home`): short tap spaces (inherits modifiers); hold toggles left Command latch
        if key == config.spaceKey {
            activePress = .physicalPending(
                key: key,
                tap: .chord(.space),
                hold: .toggleModifier(config.homeHoldModifier)
            )
            effects.append(.scheduleTimer(.physicalHold, fireAtNs: addMs(nowNs, config.physicalHoldMs)))
            return
        }

        // 6. Physical Return / Input Source (`Menu`): short tap sends Return (inherits modifiers); hold switches IME
        if key == config.returnKey {
            activePress = .physicalPending(
                key: key,
                tap: .chord(.return),
                hold: .performAction(.os(.switchInputSource))
            )
            effects.append(.scheduleTimer(.physicalHold, fireAtNs: addMs(nowNs, config.physicalHoldMs)))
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

        case .direction(let heldKey, _, _, _):
            guard heldKey == key else { return }
            effects.append(.cancelTimer(.directionHold))
            activePress = .idle

        case .repeatingChord(let heldKey, _, _, _, _, _):
            guard heldKey == key else { return }
            effects.append(.cancelTimer(.keyRepeat))
            activePress = .idle

        case .repeatingMedia(let heldKey, _, _, _):
            guard heldKey == key else { return }
            effects.append(.cancelTimer(.keyRepeat))
            activePress = .idle

        case .physicalPending(let pendingKey, let tapAction, _):
            guard pendingKey == key else { return }
            effects.append(.cancelTimer(.physicalHold))
            activePress = .idle
            switch tapAction {
            case .chord(let logicalKey):
                let chord = composeAndConsumeModifiers(baseModifiers: [], key: logicalKey)
                effects.append(.performAction(.input(.keyChord(chord))))
            case .cyclePage(let step):
                cyclePage(step: step, effects: &effects)
            case .dismiss:
                dismissLocked(effects: &effects)
            }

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
            guard case .direction(let heldKey, let dir, let startRow, let startCol) = activePress else { return }
            performHoldJump(dir, startRow: startRow, startCol: startCol)
            activePress = .consumed(key: heldKey, pressedCell: nil)

        case .keyRepeat:
            switch activePress {
            case .repeatingChord(_, let baseMods, let logicalKey, let absorbsModifiers, let intervalMs, _):
                let chord = absorbsModifiers
                    ? composeAndConsumeModifiers(baseModifiers: baseMods, key: logicalKey)
                    : KeyChord(modifiers: baseMods, key: logicalKey)
                effects.append(.performAction(.input(.keyChord(chord))))
                effects.append(.scheduleTimer(.keyRepeat, fireAtNs: addMs(nowNs, intervalMs)))
            case .repeatingMedia(_, let mediaKey, let intervalMs, _):
                effects.append(.performAction(.input(.mediaKey(mediaKey))))
                effects.append(.scheduleTimer(.keyRepeat, fireAtNs: addMs(nowNs, intervalMs)))
            default:
                break
            }

        case .physicalHold:
            guard case .physicalPending(let pendingKey, _, let holdAction) = activePress else { return }
            activePress = .consumed(key: pendingKey, pressedCell: nil)
            switch holdAction {
            case .toggleModifier(let mod):
                let nextState = cycleModifierLatch(mod)
                effects.append(.flashHint(.modifierChanged(mod, nextState)))

            case .performAction(let action):
                effects.append(.performAction(action))

            case .cycleDockPosition:
                dockPosition = dockPosition.nextCycle
                effects.append(.flashHint(.dockMoved(dockPosition)))
            }
        }
    }

    // MARK: - Cell Activation & Cursor Motion

    private mutating func activateCurrentCell(nowNs: UInt64, effects: inout [VirtualKeyboardEffect]) {
        guard let page = currentPage, let cell = page.cell(row: cursorRow, col: cursorCol) else {
            return
        }
        let cellIdx = cursorRow * page.cols + cursorCol

        switch cell.kind {
        case .control(let control):
            activateControl(control, cellIndex: cellIdx, effects: &effects)

        case .action(let action, let absorbsModifiers):
            activateAction(action, absorbsModifiers: absorbsModifiers, cellIndex: cellIdx, nowNs: nowNs, effects: &effects)
        }
    }

    private mutating func activateControl(
        _ control: VirtualKeyboardControl,
        cellIndex: Int,
        effects: inout [VirtualKeyboardEffect]
    ) {
        switch control {
        case .empty:
            activePress = .consumed(key: config.confirmKey, pressedCell: nil)

        case .modifier(let mod):
            _ = cycleModifierLatch(mod)
            activePress = .consumed(key: config.confirmKey, pressedCell: cellIndex)

        case .clearModifiers:
            let hadAny = !modifierStates.isEmpty
            modifierStates.removeAll()
            if hadAny {
                effects.append(.flashHint(.modifiersCleared))
            }
            activePress = .consumed(key: config.confirmKey, pressedCell: cellIndex)

        case .cycleDockPosition:
            dockPosition = dockPosition.nextCycle
            effects.append(.flashHint(.dockMoved(dockPosition)))
            activePress = .consumed(key: config.confirmKey, pressedCell: cellIndex)

        case .switchMonitor:
            if monitorCount > 1 {
                let nextIdx = (monitorIndex + 1) % monitorCount
                effects.append(.switchMonitor(nextIndex: nextIdx))
            } else {
                effects.append(.flashHint(.singleMonitorOnly))
            }
            activePress = .consumed(key: config.confirmKey, pressedCell: cellIndex)

        case .dismiss:
            dismissLocked(effects: &effects)
        }
    }

    private mutating func activateAction(
        _ action: Action,
        absorbsModifiers: Bool,
        cellIndex: Int,
        nowNs: UInt64,
        effects: inout [VirtualKeyboardEffect]
    ) {
        switch action {
        case .input(.keyChord(let baseChord)):
            if let logicalKey = baseChord.key {
                let chord = absorbsModifiers
                    ? composeAndConsumeModifiers(baseModifiers: baseChord.modifiers, key: logicalKey)
                    : baseChord
                effects.append(.performAction(.input(.keyChord(chord))))
                activePress = .repeatingChord(
                    key: config.confirmKey,
                    baseModifiers: baseChord.modifiers,
                    logicalKey: logicalKey,
                    absorbsModifiers: absorbsModifiers,
                    intervalMs: config.okRepeatIntervalMs,
                    pressedCell: cellIndex
                )
                effects.append(.scheduleTimer(.keyRepeat, fireAtNs: addMs(nowNs, config.okRepeatDelayMs)))
            } else if !baseChord.modifiers.isEmpty {
                effects.append(.performAction(.input(.keyChord(baseChord))))
                activePress = .consumed(key: config.confirmKey, pressedCell: cellIndex)
            }

        case .input(.mediaKey(let mediaKey)):
            effects.append(.performAction(.input(.mediaKey(mediaKey))))
            let repeatable: Bool = switch mediaKey {
            case .volumeUp, .volumeDown, .brightnessUp, .brightnessDown: true
            case .mute, .playPause, .nextTrack, .previousTrack: false
            }
            if repeatable {
                activePress = .repeatingMedia(
                    key: config.confirmKey,
                    mediaKey: mediaKey,
                    intervalMs: 110,
                    pressedCell: cellIndex
                )
                effects.append(.scheduleTimer(.keyRepeat, fireAtNs: addMs(nowNs, config.okRepeatDelayMs)))
            } else {
                activePress = .consumed(key: config.confirmKey, pressedCell: cellIndex)
            }

        case .macro(let macro):
            if !macro.steps.isEmpty {
                consumeStickyModifiers()
                effects.append(.performAction(.macro(macro)))
            }
            activePress = .consumed(key: config.confirmKey, pressedCell: cellIndex)

        case .input(.mouseClick), .input(.scrollStep), .os, .engine:
            effects.append(.performAction(action))
            activePress = .consumed(key: config.confirmKey, pressedCell: cellIndex)
        }
    }

    private func isNavigable(_ page: VirtualKeyboardPageSpec, row: Int, col: Int) -> Bool {
        guard let cell = page.cell(row: row, col: col) else { return false }
        return !cell.isEmpty
    }

    private func navigableColumns(in page: VirtualKeyboardPageSpec, row: Int) -> [Int] {
        (0..<page.cols).filter { isNavigable(page, row: row, col: $0) }
    }

    private func navigableRows(in page: VirtualKeyboardPageSpec, col: Int) -> [Int] {
        (0..<page.rows).filter { isNavigable(page, row: $0, col: col) }
    }

    /// Moves cursor by 1 logical key along `dir`, transparently skipping `.empty` layout spacers.
    /// If vertical navigation encounters a column with no other keys (e.g. moving up from `左⌘` on the centered Keypad page),
    /// steps to the next populated row and snaps to its nearest navigable column so the cursor never hits a dead-end.
    private mutating func stepCursor(_ dir: Direction2D) {
        guard let page = currentPage else { return }
        switch dir {
        case .left, .right:
            let dc = (dir == .right) ? 1 : -1
            for step in 1...page.cols {
                let c = ((cursorCol + step * dc) % page.cols + page.cols) % page.cols
                if isNavigable(page, row: cursorRow, col: c) {
                    cursorCol = c
                    return
                }
            }

        case .up, .down:
            let dr = (dir == .down) ? 1 : -1
            // 1. Prefer staying in the same column, skipping empty spacers.
            for step in 1..<page.rows {
                let r = ((cursorRow + step * dr) % page.rows + page.rows) % page.rows
                if isNavigable(page, row: r, col: cursorCol) {
                    cursorRow = r
                    return
                }
            }
            // 2. Column has no other navigable rows -> step to next non-empty row and snap to nearest column.
            for step in 1..<page.rows {
                let r = ((cursorRow + step * dr) % page.rows + page.rows) % page.rows
                let cols = navigableColumns(in: page, row: r)
                if let nearest = cols.min(by: { abs($0 - cursorCol) < abs($1 - cursorCol) }) {
                    cursorRow = r
                    cursorCol = nearest
                    return
                }
            }
        }
    }

    /// Hold-accelerated jump invoked after the 0ms initial 1-key step:
    /// - Horizontal: jumps half of the navigable keys in the current row relative to `startCol` (exact +5 on full 10-col row, zero bounce).
    /// - Vertical: snaps straight to topmost navigable row (`↑`) or bottom modifier row (`↓`), wrapping cleanly if started at the edge.
    private mutating func performHoldJump(_ dir: Direction2D, startRow: Int, startCol: Int) {
        guard let page = currentPage else { return }

        switch dir {
        case .left, .right:
            let navCols = navigableColumns(in: page, row: startRow)
            guard navCols.count > 1, let startIdx = navCols.firstIndex(of: startCol) else { return }
            let half = max(1, navCols.count / 2)
            let count = navCols.count
            let targetIdx = (dir == .right)
                ? (startIdx + half) % count
                : ((startIdx - half) % count + count) % count
            cursorRow = startRow
            cursorCol = navCols[targetIdx]

        case .down:
            let modifierRow = page.rows - 1
            let sameColRows = navigableRows(in: page, col: startCol)
            if startRow == modifierRow {
                // Started on modifier row -> wrap cleanly to topmost navigable row
                if let topSame = sameColRows.first, topSame != modifierRow {
                    cursorRow = topSame
                    cursorCol = startCol
                } else {
                    for r in 0..<modifierRow {
                        let cols = navigableColumns(in: page, row: r)
                        if let nearest = cols.min(by: { abs($0 - startCol) < abs($1 - startCol) }) {
                            cursorRow = r
                            cursorCol = nearest
                            return
                        }
                    }
                }
            } else {
                cursorRow = modifierRow
                cursorCol = startCol
                snapCursorToNavigableIfNeeded()
            }

        case .up:
            let modifierRow = page.rows - 1
            let sameColRows = navigableRows(in: page, col: startCol)
            let topNavigableRow = sameColRows.first
            if let topNavigableRow, topNavigableRow != modifierRow {
                if startRow == topNavigableRow {
                    cursorRow = modifierRow
                    cursorCol = startCol
                } else {
                    cursorRow = topNavigableRow
                    cursorCol = startCol
                }
            } else {
                // Column only has modifier row -> jump to topmost non-empty row nearest to startCol (or wrap to modifier row)
                for r in 0..<modifierRow {
                    let cols = navigableColumns(in: page, row: r)
                    if let nearest = cols.min(by: { abs($0 - startCol) < abs($1 - startCol) }) {
                        if startRow == r {
                            cursorRow = modifierRow
                            cursorCol = startCol
                        } else {
                            cursorRow = r
                            cursorCol = nearest
                        }
                        return
                    }
                }
            }
        }
    }

    private mutating func snapCursorToNavigableIfNeeded() {
        guard let page = currentPage else { return }
        cursorRow = max(0, min(cursorRow, page.rows - 1))
        cursorCol = max(0, min(cursorCol, page.cols - 1))
        if isNavigable(page, row: cursorRow, col: cursorCol) { return }

        // Prefer staying on the same row first, then nearest navigable cell (avoid jumping to modifier row unless needed).
        let sameRowCols = navigableColumns(in: page, row: cursorRow)
        if let nearest = sameRowCols.min(by: { abs($0 - cursorCol) < abs($1 - cursorCol) }) {
            cursorCol = nearest
            return
        }

        let modifierRow = page.rows - 1
        var best: (row: Int, col: Int, score: Int)?
        for r in 0..<page.rows {
            for c in 0..<page.cols where isNavigable(page, row: r, col: c) {
                let rowPenalty = (r == modifierRow && cursorRow < modifierRow) ? 100 : 0
                let score = abs(r - cursorRow) * 3 + abs(c - cursorCol) + rowPenalty
                if best == nil || score < best!.score {
                    best = (r, c, score)
                }
            }
        }
        if let best {
            cursorRow = best.row
            cursorCol = best.col
        }
    }

    private mutating func cyclePage(step: Int, effects: inout [VirtualKeyboardEffect]) {
        guard !config.pages.isEmpty else { return }
        let count = config.pages.count
        pageIndex = ((pageIndex + step) % count + count) % count
        if let page = currentPage {
            snapCursorToNavigableIfNeeded()
            effects.append(.flashHint(.pageChanged(id: page.id, name: page.name)))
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
        consumeStickyModifiers()

        return KeyChord(modifiers: combined, key: key)
    }

    @discardableResult
    private mutating func cycleModifierLatch(_ mod: ModifierKey) -> ModifierLatchState {
        let current = modifierStates[mod] ?? .off
        let next = current.nextCycle
        if next == .off {
            modifierStates.removeValue(forKey: mod)
        } else {
            modifierStates[mod] = next
        }
        return next
    }

    private mutating func consumeStickyModifiers() {
        for mod in Array(modifierStates.keys) where modifierStates[mod] == .sticky {
            modifierStates.removeValue(forKey: mod)
        }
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
        case .physicalPending:
            effects.append(.cancelTimer(.physicalHold))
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
        case .repeatingChord(_, _, _, _, _, let idx): idx
        case .repeatingMedia(_, _, _, let idx): idx
        case .consumed(_, let idx): idx
        default: nil
        }

        return VirtualKeyboardSnapshot(
            pageIndex: pageIndex,
            pageID: page.id,
            pageName: VirtualKeyboardLocalization.displayPageName(id: page.id, rawName: page.name),
            pageNames: config.pages.map { VirtualKeyboardLocalization.displayPageName(id: $0.id, rawName: $0.name) },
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
