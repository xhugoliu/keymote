import Foundation

/// Configuration for the built-in native macOS `⌘Tab` interactive App Switcher tool (`ToolID.appSwitcher`).
public struct AppSwitcherConfig: Codable, Equatable, Hashable, Sendable {
    public var name: String?
    public var icon: String?
    /// Initial hold delay (ms) before held navigation keys auto-repeat across apps.
    public var repeatDelayMs: Int
    /// Auto-repeat interval (ms) while holding a navigation key.
    public var repeatIntervalMs: Int

    public var displayName: String {
        if let custom = name?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return ToolID.appSwitcher.displayName
    }

    public var resolvedIcon: String {
        if let custom = icon?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return KeymoteIconCatalog.defaultToolIcon(for: .appSwitcher)
    }

    public init(
        name: String? = nil,
        icon: String? = nil,
        repeatDelayMs: Int = 240,
        repeatIntervalMs: Int = 110
    ) {
        self.name = name
        self.icon = icon
        self.repeatDelayMs = max(1, repeatDelayMs)
        self.repeatIntervalMs = max(1, repeatIntervalMs)
    }

    public static func rc003Default() -> AppSwitcherConfig {
        AppSwitcherConfig()
    }

    /// Generates a 13-key reference summary for the unified full-screen Overview (`总览`).
    public func keymapReference() -> HUDToolReference {
        var summaries: [KeyID: HUDKeySlotSummary] = [:]

        func slot(
            _ key: KeyID,
            primary: String,
            tap: String? = nil,
            doubleTap: String? = nil,
            hold: String? = nil,
            holdMode: HUDHoldMode? = nil,
            holdMs: Int? = nil
        ) {
            summaries[key] = HUDKeySlotSummary(
                key: key,
                primaryLabel: primary,
                secondaryLabel: nil,
                tapLabel: tap,
                doubleTapLabel: doubleTap,
                holdLabel: hold,
                holdMode: holdMode,
                holdMs: holdMs,
                isPressed: false
            )
        }

        slot(.left, primary: L10n.tr("switcher.ref.prevPrimary"), tap: L10n.tr("switcher.ref.prevTap"), hold: L10n.tr("switcher.ref.prevHold"), holdMode: .repeat, holdMs: repeatDelayMs)
        slot(.right, primary: L10n.tr("switcher.ref.nextPrimary"), tap: L10n.tr("switcher.ref.nextTap"), hold: L10n.tr("switcher.ref.nextHold"), holdMode: .repeat, holdMs: repeatDelayMs)
        slot(.up, primary: L10n.tr("switcher.ref.prevPrimary"), tap: L10n.tr("switcher.ref.prevTap"), hold: L10n.tr("switcher.ref.prevHold"), holdMode: .repeat, holdMs: repeatDelayMs)
        slot(.down, primary: L10n.tr("switcher.ref.nextPrimary"), tap: L10n.tr("switcher.ref.nextTap"), hold: L10n.tr("switcher.ref.nextHold"), holdMode: .repeat, holdMs: repeatDelayMs)
        slot(.volUp, primary: L10n.tr("switcher.ref.prevPrimary"), tap: L10n.tr("switcher.ref.prevTap"), hold: L10n.tr("switcher.ref.prevHold"), holdMode: .repeat, holdMs: repeatDelayMs)
        slot(.volDown, primary: L10n.tr("switcher.ref.nextPrimary"), tap: L10n.tr("switcher.ref.nextTap"), hold: L10n.tr("switcher.ref.nextHold"), holdMode: .repeat, holdMs: repeatDelayMs)
        slot(.menu, primary: L10n.tr("switcher.ref.nextPrimary"), tap: L10n.tr("switcher.ref.nextTap"), hold: L10n.tr("switcher.ref.nextHold"), holdMode: .repeat, holdMs: repeatDelayMs)
        slot(.ok, primary: L10n.tr("switcher.ref.confirmPrimary"), tap: L10n.tr("switcher.ref.confirmTap"))
        slot(.back, primary: L10n.tr("switcher.ref.cancelPrimary"), tap: L10n.tr("switcher.ref.cancelTap"))
        slot(.home, primary: L10n.tr("switcher.ref.hidePrimary"), tap: L10n.tr("switcher.ref.hideTap"))

        return HUDToolReference(
            id: .appSwitcher,
            name: displayName,
            symbolName: resolvedIcon,
            accentHex: nil,
            subtitle: L10n.tr("switcher.ref.subtitle"),
            keySummaries: summaries
        )
    }
}

public enum AppSwitcherDirection: Equatable, Hashable, Sendable {
    case next
    case previous
}

public enum AppSwitcherEffect: Equatable, Sendable {
    case beginSession
    case step(AppSwitcherDirection)
    case hideSelected
    case commit
    case cancel
    case scheduleRepeat(fireAtNs: UInt64)
    case cancelRepeat
}

/// Pure, deterministic state machine driving the native macOS `⌘Tab` interactive App Switcher session.
/// Guarantees clean commit/cancel semantics and zero stuck `⌘` modifiers.
public struct AppSwitcherEngine: Sendable {
    public let config: AppSwitcherConfig
    public private(set) var isActive: Bool = false
    public private(set) var isDone: Bool = false

    private var heldRepeatKey: KeyID?
    private var heldRepeatDirection: AppSwitcherDirection?

    public init(config: AppSwitcherConfig = .rc003Default()) {
        self.config = config
    }

    public mutating func begin() -> [AppSwitcherEffect] {
        isActive = true
        isDone = false
        heldRepeatKey = nil
        heldRepeatDirection = nil
        return [.beginSession]
    }

    public mutating func handleKeyEdge(_ edge: PhysicalKeyEdge) -> [AppSwitcherEffect] {
        guard isActive, !isDone else { return [] }

        switch edge.kind {
        case .down:
            return handleKeyDown(edge)
        case .up:
            return handleKeyUp(edge)
        }
    }

    public mutating func handleRepeatTimerFired(atNs nowNs: UInt64) -> [AppSwitcherEffect] {
        guard isActive, !isDone, let dir = heldRepeatDirection else { return [] }
        let nextFire = nowNs &+ UInt64(config.repeatIntervalMs) * 1_000_000
        return [.step(dir), .scheduleRepeat(fireAtNs: nextFire)]
    }

    /// Invoked when the host cancels the tool externally (Power key, 30s idle timeout, BLE disconnect, sleep, reset).
    /// Always cancels via `Esc + release ⌘` so no app is accidentally switched and `⌘` never sticks.
    public mutating func cancelExternal() -> [AppSwitcherEffect] {
        guard isActive, !isDone else { return [] }
        var effects: [AppSwitcherEffect] = []
        if heldRepeatKey != nil {
            heldRepeatKey = nil
            heldRepeatDirection = nil
            effects.append(.cancelRepeat)
        }
        isActive = false
        isDone = true
        effects.append(.cancel)
        return effects
    }

    // MARK: - Private

    private mutating func handleKeyDown(_ edge: PhysicalKeyEdge) -> [AppSwitcherEffect] {
        var effects: [AppSwitcherEffect] = []
        if heldRepeatKey != nil {
            heldRepeatKey = nil
            heldRepeatDirection = nil
            effects.append(.cancelRepeat)
        }

        switch edge.key {
        case .right, .down, .volDown, .menu:
            heldRepeatKey = edge.key
            heldRepeatDirection = .next
            let fireAt = edge.timestampNs &+ UInt64(config.repeatDelayMs) * 1_000_000
            effects.append(.step(.next))
            effects.append(.scheduleRepeat(fireAtNs: fireAt))
            return effects

        case .left, .up, .volUp:
            heldRepeatKey = edge.key
            heldRepeatDirection = .previous
            let fireAt = edge.timestampNs &+ UInt64(config.repeatDelayMs) * 1_000_000
            effects.append(.step(.previous))
            effects.append(.scheduleRepeat(fireAtNs: fireAt))
            return effects

        case .home:
            effects.append(.hideSelected)
            return effects

        case .ok:
            isActive = false
            isDone = true
            effects.append(.commit)
            return effects

        case .back:
            isActive = false
            isDone = true
            effects.append(.cancel)
            return effects

        default:
            // Swallow unbound keys safely so held `⌘` is not disturbed.
            return effects
        }
    }

    private mutating func handleKeyUp(_ edge: PhysicalKeyEdge) -> [AppSwitcherEffect] {
        guard heldRepeatKey == edge.key else { return [] }
        heldRepeatKey = nil
        heldRepeatDirection = nil
        return [.cancelRepeat]
    }
}
