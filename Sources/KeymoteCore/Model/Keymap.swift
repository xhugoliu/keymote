import Foundation

/// Global timing defaults (milliseconds) for 1KRO gesture recognition & HUD feedback.
public struct TimingConfig: Codable, Equatable, Hashable, Sendable {
    public var holdMs: Int
    public var doubleTapWindowMs: Int
    public var repeatDelayMs: Int
    public var repeatIntervalMs: Int
    public var transientTimeoutMs: Int
    public var prefixHintDelayMs: Int
    /// Auto-dismiss idle timeout (ms) for full-takeover overlays (Overview, Grid Pointer, Virtual Keyboard).
    /// Set to `0` to disable idle auto-dismiss.
    public var overlayIdleTimeoutMs: Int

    public init(
        holdMs: Int = 240,
        doubleTapWindowMs: Int = 230,
        repeatDelayMs: Int = 220,
        repeatIntervalMs: Int = 65,
        transientTimeoutMs: Int = 1500,
        prefixHintDelayMs: Int = 180,
        overlayIdleTimeoutMs: Int = 30_000
    ) {
        self.holdMs = holdMs
        self.doubleTapWindowMs = doubleTapWindowMs
        self.repeatDelayMs = repeatDelayMs
        self.repeatIntervalMs = repeatIntervalMs
        self.transientTimeoutMs = transientTimeoutMs
        self.prefixHintDelayMs = prefixHintDelayMs
        self.overlayIdleTimeoutMs = max(0, overlayIdleTimeoutMs)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.holdMs = try c.decodeIfPresent(Int.self, forKey: .holdMs) ?? 240
        self.doubleTapWindowMs = try c.decodeIfPresent(Int.self, forKey: .doubleTapWindowMs) ?? 230
        self.repeatDelayMs = try c.decodeIfPresent(Int.self, forKey: .repeatDelayMs) ?? 220
        self.repeatIntervalMs = try c.decodeIfPresent(Int.self, forKey: .repeatIntervalMs) ?? 65
        self.transientTimeoutMs = try c.decodeIfPresent(Int.self, forKey: .transientTimeoutMs) ?? 1500
        self.prefixHintDelayMs = try c.decodeIfPresent(Int.self, forKey: .prefixHintDelayMs) ?? 180
        self.overlayIdleTimeoutMs = max(0, try c.decodeIfPresent(Int.self, forKey: .overlayIdleTimeoutMs) ?? 30_000)
    }
}

/// Per-key optional timing overrides (e.g., longer hold threshold on `Power`).
public struct TimingOverride: Codable, Equatable, Hashable, Sendable {
    public var holdMs: Int?
    public var doubleTapWindowMs: Int?

    public init(holdMs: Int? = nil, doubleTapWindowMs: Int? = nil) {
        self.holdMs = holdMs
        self.doubleTapWindowMs = doubleTapWindowMs
    }
}

/// Mutually exclusive hold behavior for a single physical key.
public enum HoldAction: Codable, Equatable, Hashable, Sendable {
    /// Fires once when pressed duration reaches `holdMs`.
    case trigger(Action)
    /// Repeats while held until released.
    /// When `tap == nil && doubleTap == nil && fireOnDown == true`, fires immediately on keyDown (0ms lag).
    case `repeat`(Action, fireOnDown: Bool = true, delayMs: Int? = nil, intervalMs: Int? = nil)
    /// Stateful continuous action (begin on hold, guaranteed end on release / disconnect / reset).
    /// When `tap == nil && doubleTap == nil`, begins immediately on keyDown (0ms lag).
    case continuous(ContinuousAction)

    public var defaultHUDLabel: String {
        switch self {
        case .trigger(let action): return action.defaultHUDLabel
        case .repeat(let action, _, _, _): return action.defaultHUDLabel
        case .continuous(let continuous): return continuous.defaultHUDLabel
        }
    }

    public var overviewHUDLabel: String {
        switch self {
        case .trigger(let action): return action.overviewHUDLabel
        case .repeat(let action, _, _, _): return action.overviewHUDLabel
        case .continuous(let continuous): return continuous.overviewHUDLabel
        }
    }
}

/// Self-contained gesture binding for one key on one layer.
/// Unspecified gestures default to `nil` (no action).
public struct KeyBehavior: Codable, Equatable, Hashable, Sendable {
    public var tap: Action?
    public var doubleTap: Action?
    public var hold: HoldAction?
    public var timing: TimingOverride?
    public var hudLabel: String?

    public init(
        tap: Action? = nil,
        doubleTap: Action? = nil,
        hold: HoldAction? = nil,
        timing: TimingOverride? = nil,
        hudLabel: String? = nil
    ) {
        self.tap = tap
        self.doubleTap = doubleTap
        self.hold = hold
        self.timing = timing
        self.hudLabel = hudLabel
    }

    public var isEmpty: Bool {
        tap == nil && doubleTap == nil && hold == nil
    }

    public var resolvedPrimaryHUDLabel: String {
        if let hudLabel, !hudLabel.isEmpty { return hudLabel }
        if let tap { return tap.defaultHUDLabel }
        if let hold { return hold.defaultHUDLabel }
        if let doubleTap { return doubleTap.defaultHUDLabel }
        return ""
    }

    public var resolvedSecondaryHUDLabel: String? {
        var parts: [String] = []
        if tap != nil, let hold {
            parts.append(L10n.tr("behavior.secondaryHold", hold.defaultHUDLabel))
        }
        if let doubleTap {
            parts.append(L10n.tr("behavior.secondaryDouble", doubleTap.defaultHUDLabel))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

/// An independent keymap layer. Layers do NOT inherit or fall through to lower layers.
public struct Layer: Codable, Equatable, Identifiable, Sendable {
    public let id: LayerID
    public var name: String
    public var icon: String?
    public var accentHex: String?
    public var bindings: [KeyID: KeyBehavior]

    /// Dynamically localized display name for built-in layers when unmodified; custom user names pass through verbatim.
    public var displayName: String {
        DefaultKeymap.localizedLayerName(id: id, rawName: name)
    }

    /// Resolved SF Symbol name: custom `icon` if non-empty, otherwise the built-in/fallback icon for `id`.
    public var resolvedIcon: String {
        if let custom = icon?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return KeymoteIconCatalog.defaultLayerIcon(for: id)
    }

    public init(
        id: LayerID,
        name: String,
        icon: String? = nil,
        accentHex: String? = nil,
        bindings: [KeyID: KeyBehavior] = [:]
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.accentHex = accentHex
        self.bindings = bindings
    }
}

/// Maps one or more macOS application bundle IDs to an independent layer.
public struct AppLayerRule: Codable, Equatable, Hashable, Sendable {
    public var bundleIDs: [String]
    public var layerID: LayerID

    public init(bundleIDs: [String], layerID: LayerID) {
        self.bundleIDs = bundleIDs
        self.layerID = layerID
    }
}

/// Top-level serializable keymap profile.
/// In v1 constructed in Swift (`DefaultKeymap.make()`); in future versions decoded identically from JSON/TOML.
public struct Keymap: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var timing: TimingConfig
    public var baseLayerID: LayerID
    public var layerOrder: [LayerID]
    public var layers: [LayerID: Layer]
    public var appRules: [AppLayerRule]

    public init(
        schemaVersion: Int = 1,
        timing: TimingConfig = TimingConfig(),
        baseLayerID: LayerID = .base,
        layerOrder: [LayerID] = [],
        layers: [LayerID: Layer],
        appRules: [AppLayerRule] = []
    ) {
        self.schemaVersion = schemaVersion
        self.timing = timing
        self.baseLayerID = baseLayerID
        self.layerOrder = layerOrder
        self.layers = layers
        self.appRules = appRules
    }

    public var baseLayer: Layer {
        layers[baseLayerID] ?? Layer(id: baseLayerID, name: L10n.tr("layer.defaultFallback"), bindings: [:])
    }

    /// Layers explicitly participating in `cycleLayer` rotation (`layerOrder`).
    /// Falls back to `allOrderedLayerIDs` when `layerOrder` is empty so simple programmatic keymaps keep working.
    public var cycleLayerIDs: [LayerID] {
        var result: [LayerID] = []
        for id in layerOrder where layers[id] != nil && !result.contains(id) {
            result.append(id)
        }
        if result.isEmpty {
            return allOrderedLayerIDs
        }
        return result
    }

    /// Deterministic ordering of ALL layers (`cycleLayerIDs` first, then on-demand App/Transient layers).
    public var allOrderedLayerIDs: [LayerID] {
        var result: [LayerID] = []
        for id in layerOrder where layers[id] != nil && !result.contains(id) {
            result.append(id)
        }
        if layers[baseLayerID] != nil, !result.contains(baseLayerID) {
            result.insert(baseLayerID, at: 0)
        }
        let remaining = layers.keys
            .filter { !result.contains($0) }
            .sorted { $0.rawValue < $1.rawValue }
        result.append(contentsOf: remaining)
        return result
    }

    public func isCycleLayer(_ id: LayerID) -> Bool {
        cycleLayerIDs.contains(id)
    }

    /// Returns a concise localized role badge (`App` / `Prefix` / `On-Demand`) for non-cycle on-demand layers, or `nil` for primary cycle layers.
    public func onDemandRoleBadge(for id: LayerID) -> String? {
        guard !isCycleLayer(id) else { return nil }
        let isAppTarget = appRules.contains { $0.layerID == id }
        if isAppTarget { return L10n.tr("layer.role.app") }

        let isTransientTarget = layers.values.contains { layer in
            layer.bindings.values.contains { behavior in
                Self.actionReferencesTransientLayer(behavior.tap, target: id) ||
                    Self.actionReferencesTransientLayer(behavior.doubleTap, target: id) ||
                    Self.holdActionReferencesTransientLayer(behavior.hold, target: id)
            }
        }
        if isTransientTarget { return L10n.tr("layer.role.prefix") }
        return L10n.tr("layer.role.onDemand")
    }

    private static func actionReferencesTransientLayer(_ action: Action?, target: LayerID) -> Bool {
        guard case .engine(.pushTransient(let layerID, _)) = action else { return false }
        return layerID == target
    }

    private static func holdActionReferencesTransientLayer(_ hold: HoldAction?, target: LayerID) -> Bool {
        switch hold {
        case .trigger(let action), .repeat(let action, _, _, _):
            return actionReferencesTransientLayer(action, target: target)
        case .continuous, nil:
            return false
        }
    }
}
