import Foundation

public enum KeyEdgeKind: String, Codable, Equatable, Hashable, Sendable {
    case down
    case up
}

public struct PhysicalKeyEdge: Equatable, Hashable, Sendable {
    public let key: KeyID
    public let kind: KeyEdgeKind
    public let timestampNs: UInt64

    public init(key: KeyID, kind: KeyEdgeKind, timestampNs: UInt64) {
        self.key = key
        self.kind = kind
        self.timestampNs = timestampNs
    }
}

public enum TimerKind: String, CaseIterable, Hashable, Sendable {
    case hold
    case `repeat`
    case doubleTap
    case whichKey
    case transientTimeout
}

public enum EngineInput: Equatable, Sendable {
    case keyEdge(PhysicalKeyEdge)
    case timerFired(TimerKind, atNs: UInt64)
    case frontmostAppChanged(bundleID: String?, atNs: UInt64)
    case deviceDisconnected(atNs: UInt64)
    case reloadKeymap(Keymap, atNs: UInt64)
    case selectLockedLayer(LayerID?, atNs: UInt64)
    case closeOverlay(atNs: UInt64)
    case resetAll(atNs: UInt64)
}

public enum EngineEffect: Equatable, Sendable {
    case performAction(Action)
    case beginContinuous(ContinuousAction)
    case endContinuous(ContinuousAction)
    case scheduleTimer(TimerKind, fireAtNs: UInt64)
    case cancelTimer(TimerKind)
    case openOverlay(String)
    case closeOverlay(String)
    case forwardToOverlay(overlayID: String, edge: PhysicalKeyEdge)
}

public enum ActiveLayerSource: Equatable, Sendable {
    case base
    case app(bundleID: String)
    case locked
    case transient(depth: Int)

    public var badgeText: String {
        switch self {
        case .base: return "默认"
        case .app: return "应用"
        case .locked: return "锁定"
        case .transient(let depth): return depth > 1 ? "前缀×\(depth)" : "前缀"
        }
    }
}

public enum HUDHoldMode: String, Equatable, Sendable {
    case trigger
    case `repeat`
    case continuous

    public var badgeLabel: String {
        switch self {
        case .trigger: return "长按"
        case .repeat: return "连发"
        case .continuous: return "持续"
        }
    }
}

public struct HUDKeySlotSummary: Equatable, Sendable {
    public let key: KeyID
    public let primaryLabel: String
    public let secondaryLabel: String?
    public let tapLabel: String?
    public let doubleTapLabel: String?
    public let holdLabel: String?
    public let holdMode: HUDHoldMode?
    public let isPressed: Bool

    public init(
        key: KeyID,
        primaryLabel: String,
        secondaryLabel: String?,
        tapLabel: String? = nil,
        doubleTapLabel: String? = nil,
        holdLabel: String? = nil,
        holdMode: HUDHoldMode? = nil,
        isPressed: Bool
    ) {
        self.key = key
        self.primaryLabel = primaryLabel
        self.secondaryLabel = secondaryLabel
        self.tapLabel = tapLabel
        self.doubleTapLabel = doubleTapLabel
        self.holdLabel = holdLabel
        self.holdMode = holdMode
        self.isPressed = isPressed
    }
}

public struct HUDLayerItem: Equatable, Identifiable, Sendable {
    public let id: LayerID
    public let name: String

    public init(id: LayerID, name: String) {
        self.id = id
        self.name = name
    }
}

/// Immutable, read-only HUD state projection produced by `KeymoteEngine`.
public struct HUDSnapshot: Equatable, Sendable {
    public let activeLayerID: LayerID
    public let activeLayerName: String
    public let activeLayerAccentHex: String?
    public let source: ActiveLayerSource
    public let activeOverlayID: String?
    public let showWhichKeyCard: Bool
    public let pressedKey: KeyID?
    public let activeContinuousLabel: String?
    public let keySummaries: [KeyID: HUDKeySlotSummary]
    public let availableLayers: [HUDLayerItem]

    public init(
        activeLayerID: LayerID,
        activeLayerName: String,
        activeLayerAccentHex: String?,
        source: ActiveLayerSource,
        activeOverlayID: String?,
        showWhichKeyCard: Bool,
        pressedKey: KeyID?,
        activeContinuousLabel: String?,
        keySummaries: [KeyID: HUDKeySlotSummary],
        availableLayers: [HUDLayerItem]
    ) {
        self.activeLayerID = activeLayerID
        self.activeLayerName = activeLayerName
        self.activeLayerAccentHex = activeLayerAccentHex
        self.source = source
        self.activeOverlayID = activeOverlayID
        self.showWhichKeyCard = showWhichKeyCard
        self.pressedKey = pressedKey
        self.activeContinuousLabel = activeContinuousLabel
        self.keySummaries = keySummaries
        self.availableLayers = availableLayers
    }
}

public struct EngineOutput: Equatable, Sendable {
    public let effects: [EngineEffect]
    public let hud: HUDSnapshot

    public init(effects: [EngineEffect], hud: HUDSnapshot) {
        self.effects = effects
        self.hud = hud
    }
}
