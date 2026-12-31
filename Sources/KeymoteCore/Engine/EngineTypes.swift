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
    case prefixHint
    case transientTimeout
    case overlayIdle
}

public enum EngineInput: Equatable, Sendable {
    case keyEdge(PhysicalKeyEdge)
    case timerFired(TimerKind, atNs: UInt64)
    case frontmostAppChanged(bundleID: String?, atNs: UInt64)
    case deviceDisconnected(atNs: UInt64)
    case reloadKeymap(Keymap, atNs: UInt64)
    case reloadProfile(KeymoteProfile, atNs: UInt64)
    case selectLayer(LayerID?, atNs: UInt64)
    case performEngineAction(EngineAction, atNs: UInt64)
    case closeTool(atNs: UInt64)
    case resetAll(atNs: UInt64)
    case refreshLocalization(profile: KeymoteProfile)
}

public enum EngineEffect: Equatable, Sendable {
    case performAction(Action)
    case beginContinuous(ContinuousAction)
    case endContinuous(ContinuousAction)
    case scheduleTimer(TimerKind, fireAtNs: UInt64)
    case cancelTimer(TimerKind)
    case openTool(ToolID)
    case closeTool(ToolID)
    case forwardToTool(toolID: ToolID, edge: PhysicalKeyEdge)
    case openSettings(OverviewTarget)
}

public enum ActiveLayerSource: Equatable, Sendable {
    case regular
    case transient(depth: Int)

    /// Only transient prefix layers display a mode badge in the UI.
    public var badgeText: String? {
        switch self {
        case .regular: return nil
        case .transient(let depth): return depth > 1 ? L10n.tr("source.prefixDepth", depth) : L10n.tr("source.prefix")
        }
    }
}

public enum HUDHoldMode: String, Equatable, Sendable {
    case trigger
    case `repeat`
    case continuous

    public var badgeLabel: String {
        switch self {
        case .trigger: return L10n.tr("holdMode.trigger")
        case .repeat: return L10n.tr("holdMode.repeat")
        case .continuous: return L10n.tr("holdMode.continuous")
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
    public let doubleTapMs: Int?
    public let holdMs: Int?
    public let isPressed: Bool

    public init(
        key: KeyID,
        primaryLabel: String,
        secondaryLabel: String?,
        tapLabel: String? = nil,
        doubleTapLabel: String? = nil,
        holdLabel: String? = nil,
        holdMode: HUDHoldMode? = nil,
        doubleTapMs: Int? = nil,
        holdMs: Int? = nil,
        isPressed: Bool
    ) {
        self.key = key
        self.primaryLabel = primaryLabel
        self.secondaryLabel = secondaryLabel
        self.tapLabel = tapLabel
        self.doubleTapLabel = doubleTapLabel
        self.holdLabel = holdLabel
        self.holdMode = holdMode
        self.doubleTapMs = doubleTapMs
        self.holdMs = holdMs
        self.isPressed = isPressed
    }
}

public struct HUDLayerItem: Equatable, Identifiable, Sendable {
    public let id: LayerID
    public let name: String
    public let icon: String
    public let accentHex: String?
    public let isCycleLayer: Bool
    public let roleBadge: String?

    public init(
        id: LayerID,
        name: String,
        icon: String? = nil,
        accentHex: String? = nil,
        isCycleLayer: Bool = true,
        roleBadge: String? = nil
    ) {
        self.id = id
        self.name = name
        self.icon = icon ?? KeymoteIconCatalog.defaultLayerIcon(for: id)
        self.accentHex = accentHex
        self.isCycleLayer = isCycleLayer
        self.roleBadge = roleBadge
    }
}

/// Identifies which tab is currently displayed in the full-screen Overview (`总览`).
public enum OverviewTarget: Equatable, Hashable, Sendable {
    case layer(LayerID)
    case tool(ToolID)
}

/// Declarative 13-key reference projection for a built-in interactive Tool (`GridPointer`, `VirtualKeyboard`, etc.)
/// so the full-screen Overview can display all tool-owned key bindings uniformly alongside regular layers.
public struct HUDToolReference: Equatable, Identifiable, Sendable {
    public let id: ToolID
    public let name: String
    public let symbolName: String
    public let accentHex: String?
    public let subtitle: String
    public let keySummaries: [KeyID: HUDKeySlotSummary]

    public init(
        id: ToolID,
        name: String,
        symbolName: String,
        accentHex: String?,
        subtitle: String,
        keySummaries: [KeyID: HUDKeySlotSummary]
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.accentHex = accentHex
        self.subtitle = subtitle
        self.keySummaries = keySummaries
    }
}

/// Immutable, read-only HUD state projection produced by `KeymoteEngine`.
public struct HUDSnapshot: Equatable, Sendable {
    public let activeLayerID: LayerID
    public let activeLayerName: String
    public let activeLayerIcon: String
    public let activeLayerAccentHex: String?
    public let source: ActiveLayerSource
    public let activeToolID: ToolID?
    public let showOverview: Bool
    public let isOverviewInteractive: Bool
    public let overviewTarget: OverviewTarget
    public let overviewTitle: String
    public let overviewAccentHex: String?
    public let overviewSubtitle: String?
    public let pressedKey: KeyID?
    public let activeContinuousLabel: String?
    public let keySummaries: [KeyID: HUDKeySlotSummary]
    public let availableLayers: [HUDLayerItem]
    public let availableTools: [HUDToolReference]

    public init(
        activeLayerID: LayerID,
        activeLayerName: String,
        activeLayerIcon: String? = nil,
        activeLayerAccentHex: String?,
        source: ActiveLayerSource,
        activeToolID: ToolID?,
        showOverview: Bool,
        isOverviewInteractive: Bool = false,
        overviewTarget: OverviewTarget? = nil,
        overviewTitle: String? = nil,
        overviewAccentHex: String? = nil,
        overviewSubtitle: String? = nil,
        pressedKey: KeyID?,
        activeContinuousLabel: String?,
        keySummaries: [KeyID: HUDKeySlotSummary],
        availableLayers: [HUDLayerItem],
        availableTools: [HUDToolReference] = []
    ) {
        self.activeLayerID = activeLayerID
        self.activeLayerName = activeLayerName
        self.activeLayerIcon = activeLayerIcon ?? KeymoteIconCatalog.defaultLayerIcon(for: activeLayerID)
        self.activeLayerAccentHex = activeLayerAccentHex
        self.source = source
        self.activeToolID = activeToolID
        self.showOverview = showOverview
        self.isOverviewInteractive = isOverviewInteractive
        self.overviewTarget = overviewTarget ?? .layer(activeLayerID)
        self.overviewTitle = overviewTitle ?? activeLayerName
        self.overviewAccentHex = overviewAccentHex ?? activeLayerAccentHex
        self.overviewSubtitle = overviewSubtitle
        self.pressedKey = pressedKey
        self.activeContinuousLabel = activeContinuousLabel
        self.keySummaries = keySummaries
        self.availableLayers = availableLayers
        self.availableTools = availableTools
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
