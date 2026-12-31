import Foundation

/// Explicit left/right modifier keys so modifier-only chords (e.g. WeType voice hotkeys)
/// synthesize exact left/right hardware `flagsChanged` events on macOS.
public enum ModifierKey: String, Codable, CaseIterable, Hashable, Sendable {
    case leftControl
    case rightControl
    case leftShift
    case rightShift
    case leftOption
    case rightOption
    case leftCommand
    case rightCommand
    case fn

    /// Language-independent canonical symbol stored in built-in presets (e.g. Virtual Keyboard modifier cells).
    public var canonicalSymbol: String {
        switch self {
        case .leftControl: return "L⌃"
        case .rightControl: return "R⌃"
        case .leftShift: return "L⇧"
        case .rightShift: return "R⇧"
        case .leftOption: return "L⌥"
        case .rightOption: return "R⌥"
        case .leftCommand: return "L⌘"
        case .rightCommand: return "R⌘"
        case .fn: return "fn"
        }
    }

    public var shortSymbol: String {
        switch self {
        case .leftControl: return L10n.tr("mod.leftControl")
        case .rightControl: return L10n.tr("mod.rightControl")
        case .leftShift: return L10n.tr("mod.leftShift")
        case .rightShift: return L10n.tr("mod.rightShift")
        case .leftOption: return L10n.tr("mod.leftOption")
        case .rightOption: return L10n.tr("mod.rightOption")
        case .leftCommand: return L10n.tr("mod.leftCommand")
        case .rightCommand: return L10n.tr("mod.rightCommand")
        case .fn: return L10n.tr("mod.fn")
        }
    }

    /// Compact symbol omitting Left/Right side prefix for clean Overview display
    /// (underlying `ModifierKey` values still distinguish left vs right hardware keys).
    public var compactSymbol: String {
        switch self {
        case .leftControl, .rightControl: return "⌃"
        case .leftShift, .rightShift: return "⇧"
        case .leftOption, .rightOption: return "⌥"
        case .leftCommand, .rightCommand: return "⌘"
        case .fn: return "fn"
        }
    }
}

/// Platform-independent logical keyboard keys (mapped to macOS CGKeyCode in `KeymoteMac`).
public enum KeyboardKey: String, Codable, CaseIterable, Hashable, Sendable {
    case a, b, c, d, e, f, g, h, i, j, k, l, m
    case n, o, p, q, r, s, t, u, v, w, x, y, z
    case digit0, digit1, digit2, digit3, digit4, digit5, digit6, digit7, digit8, digit9
    case `return`, escape, tab, space, delete, forwardDelete
    case upArrow, downArrow, leftArrow, rightArrow
    case home, end, pageUp, pageDown
    case leftBracket, rightBracket, minus, equal, comma, period, slash, backslash, semicolon, quote, grave
    case f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12
    case f13, f14, f15, f16, f17, f18, f19, f20
    case keypad0, keypad1, keypad2, keypad3, keypad4, keypad5, keypad6, keypad7, keypad8, keypad9
    case keypadDecimal, keypadPlus, keypadMinus, keypadMultiply, keypadDivide, keypadEquals, keypadClear, keypadEnter

    public var displayLabel: String {
        switch self {
        case .return: return "↩"
        case .escape: return "Esc"
        case .tab: return "⇥"
        case .space: return "Space"
        case .delete: return "⌫"
        case .forwardDelete: return "⌦"
        case .upArrow: return "↑"
        case .downArrow: return "↓"
        case .leftArrow: return "←"
        case .rightArrow: return "→"
        case .home: return "Home"
        case .end: return "End"
        case .pageUp: return "PgUp"
        case .pageDown: return "PgDn"
        case .leftBracket: return "["
        case .rightBracket: return "]"
        case .minus: return "-"
        case .equal: return "="
        case .comma: return ","
        case .period: return "."
        case .slash: return "/"
        case .backslash: return "\\"
        case .semicolon: return ";"
        case .quote: return "'"
        case .grave: return "`"
        case .keypadDecimal: return "KP."
        case .keypadPlus: return "KP+"
        case .keypadMinus: return "KP-"
        case .keypadMultiply: return "KP*"
        case .keypadDivide: return "KP/"
        case .keypadEquals: return "KP="
        case .keypadClear: return "Clr"
        case .keypadEnter: return "⌤"
        default:
            if rawValue.hasPrefix("digit") {
                return String(rawValue.dropFirst(5))
            }
            if rawValue.hasPrefix("keypad") {
                return "KP" + String(rawValue.dropFirst(6))
            }
            return rawValue.uppercased()
        }
    }
}

/// A keyboard chord: supports both regular shortcuts (`modifiers` + `key`)
/// and pure modifier-only chords (`key == nil`, e.g., `leftControl + leftShift + leftCommand`).
public struct KeyChord: Codable, Equatable, Hashable, Sendable {
    public var modifiers: [ModifierKey]
    public var key: KeyboardKey?

    public init(modifiers: [ModifierKey] = [], key: KeyboardKey? = nil) {
        self.modifiers = modifiers
        self.key = key
    }

    public var isModifierOnly: Bool {
        key == nil && !modifiers.isEmpty
    }

    public var displayLabel: String {
        let mods = modifiers.map(\.shortSymbol).joined()
        if let key {
            return mods + key.displayLabel
        }
        return mods.isEmpty ? L10n.tr("mod.emptyChord") : mods
    }

    /// Side-neutral label for Overview cards (e.g. `⌘W`, `⌃⇧⇥`, `⌃⇧⌘`).
    public var overviewDisplayLabel: String {
        let mods = modifiers.map(\.compactSymbol).joined()
        if let key {
            return mods + key.displayLabel
        }
        return mods.isEmpty ? L10n.tr("mod.emptyChord") : mods
    }
}

public enum MouseButton: String, Codable, Equatable, Hashable, Sendable {
    case left
    case right
    case middle

    public var displayLabel: String {
        switch self {
        case .left: return L10n.tr("mouse.left")
        case .right: return L10n.tr("mouse.right")
        case .middle: return L10n.tr("mouse.middle")
        }
    }
}

public enum Direction2D: String, Codable, Equatable, Hashable, Sendable {
    case up
    case down
    case left
    case right

    public var symbol: String {
        switch self {
        case .up: return "↑"
        case .down: return "↓"
        case .left: return "←"
        case .right: return "→"
        }
    }
}

public enum ScrollDirection: String, Codable, Equatable, Hashable, Sendable {
    case up
    case down
    case left
    case right

    public var displayLabel: String {
        switch self {
        case .up: return L10n.tr("scroll.up")
        case .down: return L10n.tr("scroll.down")
        case .left: return L10n.tr("scroll.left")
        case .right: return L10n.tr("scroll.right")
        }
    }
}

public enum MediaKey: String, Codable, Equatable, Hashable, Sendable {
    case volumeUp
    case volumeDown
    case mute
    case brightnessUp
    case brightnessDown
    case playPause
    case nextTrack
    case previousTrack

    public var displayLabel: String {
        switch self {
        case .volumeUp: return L10n.tr("media.volumeUp")
        case .volumeDown: return L10n.tr("media.volumeDown")
        case .mute: return L10n.tr("media.mute")
        case .brightnessUp: return L10n.tr("media.brightnessUp")
        case .brightnessDown: return L10n.tr("media.brightnessDown")
        case .playPause: return L10n.tr("media.playPause")
        case .nextTrack: return L10n.tr("media.nextTrack")
        case .previousTrack: return L10n.tr("media.previousTrack")
        }
    }
}

/// High-level classification of global reusable `Action` values (useful for future config UI & schemas).
public enum ActionCategory: String, Codable, CaseIterable, Hashable, Sendable {
    /// Engine-internal layer / overview / tool orchestration.
    case engine
    /// Pure HID event synthesis (keyboard chords, mouse clicks, scroll steps, media keys).
    case input
    /// Direct native macOS OS API / Workspace / Carbon TIS / process invocation.
    case os
    /// Ordered multi-step macro sequence.
    case macro

    public var displayName: String {
        switch self {
        case .engine: return L10n.tr("actionCat.engine")
        case .input: return L10n.tr("actionCat.input")
        case .os: return L10n.tr("actionCat.os")
        case .macro: return L10n.tr("actionCat.macro")
        }
    }
}

/// Engine-internal orchestration actions (layer stack, overview, tool launch, reset).
/// Resolved purely inside `KeymoteEngine` without directly calling OS APIs.
public enum EngineAction: Codable, Equatable, Hashable, Sendable {
    case setLayer(LayerID)
    case toggleLayer(LayerID)
    case cycleLayer(step: Int)
    case resetLayer
    case pushTransient(LayerID, timeoutMs: Int? = nil)
    case popTransient
    case toggleOverview
    case openTool(ToolID)
    case resetAll

    public var defaultHUDLabel: String {
        switch self {
        case .setLayer(let id): return L10n.tr("action.setLayer", DefaultKeymap.localizedDefaultLayerName(for: id) ?? id.rawValue)
        case .toggleLayer(let id): return L10n.tr("action.toggleLayer", DefaultKeymap.localizedDefaultLayerName(for: id) ?? id.rawValue)
        case .cycleLayer(let step): return step >= 0 ? L10n.tr("action.cycleLayerNext") : L10n.tr("action.cycleLayerPrev")
        case .resetLayer: return L10n.tr("action.resetLayer")
        case .pushTransient(let id, _): return L10n.tr("action.pushTransient", DefaultKeymap.localizedDefaultLayerName(for: id) ?? id.rawValue)
        case .popTransient: return L10n.tr("action.popTransient")
        case .toggleOverview: return L10n.tr("action.toggleOverview")
        case .openTool(let id): return id.displayName
        case .resetAll: return L10n.tr("action.resetAll")
        }
    }
}

/// Pure HID-synthesized input actions (keyboard events, mouse clicks, discrete scroll, media keys).
/// Independent of macOS app/workspace APIs.
public enum InputAction: Codable, Equatable, Hashable, Sendable {
    case keyChord(KeyChord)
    case mouseClick(MouseButton)
    case scrollStep(ScrollDirection, pixels: Int)
    case mediaKey(MediaKey)

    public var defaultHUDLabel: String {
        switch self {
        case .keyChord(let chord): return chord.displayLabel
        case .mouseClick(let btn): return btn.displayLabel
        case .scrollStep(let dir, _): return dir.displayLabel
        case .mediaKey(let media): return media.displayLabel
        }
    }

    public var overviewHUDLabel: String {
        switch self {
        case .keyChord(let chord): return chord.overviewDisplayLabel
        default: return defaultHUDLabel
        }
    }
}

/// Direct native macOS system / Workspace / Carbon TIS / CLI process API actions.
/// Unlike `InputAction`, these invoke OS APIs or system services directly rather than faking shortcuts.
public enum OSAction: Codable, Equatable, Hashable, Sendable {
    case missionControl
    case showDesktop
    case appExpose
    case launchpad
    case screenshotToolbar
    case switchInputSource
    case voiceToggle(KeyChord, tapCount: Int = 1)
    case cycleVoiceMicSource
    case setVoiceMicSource(VoiceMicSource)
    case activateApp(bundleID: String)
    case runCommand(CommandSpec)

    public var defaultHUDLabel: String {
        switch self {
        case .missionControl: return L10n.tr("action.missionControl")
        case .showDesktop: return L10n.tr("action.showDesktop")
        case .appExpose: return L10n.tr("action.appExpose")
        case .launchpad: return L10n.tr("action.launchpad")
        case .screenshotToolbar: return L10n.tr("action.screenshotToolbar")
        case .switchInputSource: return L10n.tr("action.switchInputSource")
        case .voiceToggle(let chord, let tapCount):
            if tapCount == 2 { return L10n.tr("action.voiceToggleDouble", chord.displayLabel) }
            if tapCount > 2 { return L10n.tr("action.voiceToggleMulti", chord.displayLabel, tapCount) }
            return chord.displayLabel
        case .cycleVoiceMicSource: return L10n.tr("action.cycleVoiceMicSource")
        case .setVoiceMicSource(let source): return L10n.tr("action.setVoiceMicSource", source.shortLabel)
        case .activateApp(let bundleID): return bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        case .runCommand(let spec): return spec.label ?? URL(fileURLWithPath: spec.executable).lastPathComponent
        }
    }

    public var overviewHUDLabel: String {
        switch self {
        case .voiceToggle(let chord, let tapCount):
            if tapCount == 2 { return L10n.tr("action.voiceToggleDouble", chord.overviewDisplayLabel) }
            if tapCount > 2 { return L10n.tr("action.voiceToggleMulti", chord.overviewDisplayLabel, tapCount) }
            return chord.overviewDisplayLabel
        default:
            return defaultHUDLabel
        }
    }
}

/// One atomic non-recursive step inside a `MacroAction`.
public enum MacroStep: Codable, Equatable, Hashable, Sendable {
    case input(InputAction)
    case os(OSAction)
    case delay(ms: Int)

    public static func keyChord(_ chord: KeyChord) -> MacroStep {
        .input(.keyChord(chord))
    }

    public static func mouseClick(_ button: MouseButton) -> MacroStep {
        .input(.mouseClick(button))
    }

    public static func mediaKey(_ key: MediaKey) -> MacroStep {
        .input(.mediaKey(key))
    }
}

/// Ordered multi-step sequence macro (e.g., paired auto-centering symbols, window screenshot, or app+shortcut chains).
/// Non-recursive by construction so serialization and execution cannot loop.
public struct MacroAction: Codable, Equatable, Hashable, Sendable {
    public var steps: [MacroStep]
    /// Default inter-step pause (ms) inserted automatically between consecutive non-delay steps.
    public var defaultDelayMs: Int
    public var label: String?

    public init(steps: [MacroStep], defaultDelayMs: Int = 16, label: String? = nil) {
        self.steps = steps
        self.defaultDelayMs = max(0, defaultDelayMs)
        self.label = label
    }

    /// Convenience builder for a pure keyboard chord sequence macro.
    public static func chordSequence(
        _ chords: [KeyChord],
        stepDelayMs: Int = 16,
        label: String? = nil
    ) -> MacroAction {
        MacroAction(
            steps: chords.map { .keyChord($0) },
            defaultDelayMs: stepDelayMs,
            label: label
        )
    }

    /// Returns true when the macro represents a 3-step paired symbol auto-center pattern (`open`, `close`, `←`).
    public var isAutoCenterPair: Bool {
        guard steps.count == 3,
              case .input(.keyChord) = steps[0],
              case .input(.keyChord) = steps[1],
              case .input(.keyChord(let last)) = steps[2],
              last.key == .leftArrow, last.modifiers.isEmpty else {
            return false
        }
        return true
    }

    public var defaultHUDLabel: String {
        if let label, !label.isEmpty { return label }
        return L10n.tr("action.macroSteps", steps.count)
    }
}

public struct CommandSpec: Codable, Equatable, Hashable, Sendable {
    public var executable: String
    public var arguments: [String]
    public var label: String?

    public init(executable: String, arguments: [String] = [], label: String? = nil) {
        self.executable = executable
        self.arguments = arguments
        self.label = label
    }
}

public struct PointerSpeedProfile: Codable, Equatable, Hashable, Sendable {
    /// Immediate micro-nudge (points) fired right on keyDown so brief taps can fine-aim.
    public var initialNudgePt: Double
    /// Starting continuous speed (points/sec).
    public var startSpeedPtPerSec: Double
    /// Peak continuous speed (points/sec) after ramping.
    public var maxSpeedPtPerSec: Double
    /// Seconds to ramp from `startSpeedPtPerSec` to `maxSpeedPtPerSec`.
    public var rampDurationSec: Double
    /// Curve exponent (> 1.0 stays slower & precise longer before accelerating).
    public var accelerationExponent: Double

    public init(
        initialNudgePt: Double = 4.0,
        startSpeedPtPerSec: Double = 220.0,
        maxSpeedPtPerSec: Double = 1200.0,
        rampDurationSec: Double = 0.50,
        accelerationExponent: Double = 1.5
    ) {
        self.initialNudgePt = initialNudgePt
        self.startSpeedPtPerSec = startSpeedPtPerSec
        self.maxSpeedPtPerSec = maxSpeedPtPerSec
        self.rampDurationSec = rampDurationSec
        self.accelerationExponent = accelerationExponent
    }

    public static let `default` = PointerSpeedProfile()
}

public struct ScrollSpeedProfile: Codable, Equatable, Hashable, Sendable {
    /// Immediate pixel scroll nudge on press so quick taps perform a clean small scroll.
    public var initialNudgePx: Double
    /// Starting continuous scroll speed (pixels/sec).
    public var startSpeedPxPerSec: Double
    /// Peak continuous scroll speed (pixels/sec).
    public var maxSpeedPxPerSec: Double
    /// Seconds to ramp from start to max speed.
    public var rampDurationSec: Double
    /// Curve exponent.
    public var accelerationExponent: Double
    /// Optional flip for users preferring opposite scroll direction.
    public var invertDirection: Bool

    public init(
        initialNudgePx: Double = 16.0,
        startSpeedPxPerSec: Double = 320.0,
        maxSpeedPxPerSec: Double = 1100.0,
        rampDurationSec: Double = 0.45,
        accelerationExponent: Double = 1.2,
        invertDirection: Bool = false
    ) {
        self.initialNudgePx = initialNudgePx
        self.startSpeedPxPerSec = startSpeedPxPerSec
        self.maxSpeedPxPerSec = maxSpeedPxPerSec
        self.rampDurationSec = rampDurationSec
        self.accelerationExponent = accelerationExponent
        self.invertDirection = invertDirection
    }

    public static let `default` = ScrollSpeedProfile()
}

/// Unified discrete action bound anywhere across physical remote layers, Virtual Keyboard cells, or future tools.
/// Cleanly categorized into:
/// - `.engine(EngineAction)`: internal layer / overview / tool orchestration
/// - `.input(InputAction)`: pure HID keyboard / mouse / scroll / media synthesis
/// - `.os(OSAction)`: direct macOS OS / Workspace / Carbon TIS / CLI APIs
/// - `.macro(MacroAction)`: ordered multi-step macro sequences
///
/// Tool-private UI mechanics (e.g. OSK modifier latches, dock cycling, Grid quadtree steps)
/// are intentionally excluded from `Action` and live in each tool's private control type.
public enum Action: Codable, Equatable, Hashable, Sendable {
    case engine(EngineAction)
    case input(InputAction)
    case os(OSAction)
    case macro(MacroAction)

    public var category: ActionCategory {
        switch self {
        case .engine: return .engine
        case .input: return .input
        case .os: return .os
        case .macro: return .macro
        }
    }

    public var defaultHUDLabel: String {
        switch self {
        case .engine(let action): return action.defaultHUDLabel
        case .input(let action): return action.defaultHUDLabel
        case .os(let action): return action.defaultHUDLabel
        case .macro(let action): return action.defaultHUDLabel
        }
    }

    public var overviewHUDLabel: String {
        switch self {
        case .engine(let action): return action.defaultHUDLabel
        case .input(let action): return action.overviewHUDLabel
        case .os(let action): return action.overviewHUDLabel
        case .macro(let action): return action.defaultHUDLabel
        }
    }

    // MARK: - Ergonomic Static Constructors (Swift DSL)

    public static func setLayer(_ id: LayerID) -> Action { .engine(.setLayer(id)) }
    public static func toggleLayer(_ id: LayerID) -> Action { .engine(.toggleLayer(id)) }
    public static func cycleLayer(step: Int) -> Action { .engine(.cycleLayer(step: step)) }
    public static var resetLayer: Action { .engine(.resetLayer) }
    public static func pushTransient(_ id: LayerID, timeoutMs: Int? = nil) -> Action { .engine(.pushTransient(id, timeoutMs: timeoutMs)) }
    public static var popTransient: Action { .engine(.popTransient) }
    public static var toggleOverview: Action { .engine(.toggleOverview) }
    public static func openTool(_ id: ToolID) -> Action { .engine(.openTool(id)) }
    public static var resetAll: Action { .engine(.resetAll) }

    public static func keyChord(_ chord: KeyChord) -> Action { .input(.keyChord(chord)) }
    public static func mouseClick(_ button: MouseButton) -> Action { .input(.mouseClick(button)) }
    public static func scrollStep(_ direction: ScrollDirection, pixels: Int) -> Action { .input(.scrollStep(direction, pixels: pixels)) }
    public static func mediaKey(_ key: MediaKey) -> Action { .input(.mediaKey(key)) }

    public static func activateApp(bundleID: String) -> Action { .os(.activateApp(bundleID: bundleID)) }
    public static func runCommand(_ spec: CommandSpec) -> Action { .os(.runCommand(spec)) }
    public static func voiceToggle(_ chord: KeyChord, tapCount: Int = 1) -> Action {
        .os(.voiceToggle(chord, tapCount: max(1, tapCount)))
    }
    public static var cycleVoiceMicSource: Action { .os(.cycleVoiceMicSource) }
    public static func setVoiceMicSource(_ source: VoiceMicSource) -> Action { .os(.setVoiceMicSource(source)) }

    public static func chordSequence(_ chords: [KeyChord], stepDelayMs: Int = 16, label: String? = nil) -> Action {
        .macro(.chordSequence(chords, stepDelayMs: stepDelayMs, label: label))
    }
}

/// Stateful begin-on-hold / end-on-release action (guaranteed cleanup on keyUp / disconnect / reset).
public enum ContinuousAction: Codable, Equatable, Hashable, Sendable {
    case holdChord(KeyChord)
    case voicePushToTalk(KeyChord)
    case movePointer(Direction2D, profile: PointerSpeedProfile = .default)
    case smoothScroll(ScrollDirection, profile: ScrollSpeedProfile = .default)
    case peekOverview

    public var defaultHUDLabel: String {
        switch self {
        case .holdChord(let chord): return chord.overviewDisplayLabel
        case .voicePushToTalk: return L10n.tr("continuous.voicePTT")
        case .movePointer(let dir, _): return L10n.tr("continuous.movePointer", dir.symbol)
        case .smoothScroll(let dir, _): return dir.displayLabel
        case .peekOverview: return L10n.tr("continuous.peekOverview")
        }
    }

    public var overviewHUDLabel: String {
        switch self {
        case .holdChord(let chord): return chord.overviewDisplayLabel
        case .voicePushToTalk(let chord): return chord.overviewDisplayLabel
        default: return defaultHUDLabel
        }
    }
}
