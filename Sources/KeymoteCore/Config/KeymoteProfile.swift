import Foundation

/// Global default motion curves inherited by continuous pointer/scroll actions unless overridden per key.
public struct MotionConfig: Codable, Equatable, Hashable, Sendable {
    public var pointer: PointerSpeedProfile
    public var scroll: ScrollSpeedProfile

    public init(
        pointer: PointerSpeedProfile = .default,
        scroll: ScrollSpeedProfile = .default
    ) {
        self.pointer = pointer
        self.scroll = scroll
    }

    public static let `default` = MotionConfig()
}

/// Static declarative voice session timing & fallback policy (kept strictly separate from runtime mic source selection).
public struct VoiceTimingConfig: Codable, Equatable, Hashable, Sendable {
    public var fallbackToSystemWhenUnavailable: Bool
    public var commitGraceMs: Int
    public var drainTimeoutMs: Int
    public var preRollMaxMs: Int

    public init(
        fallbackToSystemWhenUnavailable: Bool = true,
        commitGraceMs: Int = 250,
        drainTimeoutMs: Int = 350,
        preRollMaxMs: Int = 1500
    ) {
        self.fallbackToSystemWhenUnavailable = fallbackToSystemWhenUnavailable
        self.commitGraceMs = max(0, commitGraceMs)
        self.drainTimeoutMs = max(50, drainTimeoutMs)
        self.preRollMaxMs = max(200, preRollMaxMs)
    }

    public static let `default` = VoiceTimingConfig()
}

/// Screen alignment for the non-activating floating HUD status pill.
public enum HUDPillPosition: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case top
    case bottom
    case left
    case right
    case center

    public var displayLabel: String {
        switch self {
        case .top: return L10n.tr("hud.pos.top")
        case .bottom: return L10n.tr("hud.pos.bottom")
        case .left: return L10n.tr("hud.pos.left")
        case .right: return L10n.tr("hud.pos.right")
        case .center: return L10n.tr("hud.pos.center")
        }
    }
}

/// Static declarative HUD appearance & placement settings.
public struct HUDConfig: Codable, Equatable, Hashable, Sendable {
    public var pillPosition: HUDPillPosition

    public init(pillPosition: HUDPillPosition = .bottom) {
        self.pillPosition = pillPosition
    }

    public static let `default` = HUDConfig()
}

/// Unified top-level declarative configuration payload consumed by `KeymoteEngine`, tools, and `KeymoteRuntime`.
public struct KeymoteProfile: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var keymap: Keymap
    public var motion: MotionConfig
    public var hud: HUDConfig
    public var toolFallbackKeys: [ToolID: Set<KeyID>]
    public var gridPointer: GridPointerConfig
    public var virtualKeyboard: VirtualKeyboardConfig
    public var toolPalette: ToolPaletteConfig
    public var appSwitcher: AppSwitcherConfig
    public var voiceTiming: VoiceTimingConfig

    public init(
        schemaVersion: Int = KeymoteProfile.currentSchemaVersion,
        keymap: Keymap,
        motion: MotionConfig = .default,
        hud: HUDConfig = .default,
        toolFallbackKeys: [ToolID: Set<KeyID>] = DefaultKeymap.defaultToolFallbackKeys,
        gridPointer: GridPointerConfig = .rc003Default(),
        virtualKeyboard: VirtualKeyboardConfig = .rc003Default(),
        toolPalette: ToolPaletteConfig = .rc003Default(),
        appSwitcher: AppSwitcherConfig = .rc003Default(),
        voiceTiming: VoiceTimingConfig = .default
    ) {
        self.schemaVersion = schemaVersion
        self.keymap = keymap
        self.motion = motion
        self.hud = hud
        self.toolFallbackKeys = toolFallbackKeys
        self.gridPointer = gridPointer
        self.virtualKeyboard = virtualKeyboard
        self.toolPalette = toolPalette
        self.appSwitcher = appSwitcher
        self.voiceTiming = voiceTiming
    }

    public static func builtinDefault() -> KeymoteProfile {
        KeymoteProfile(
            schemaVersion: currentSchemaVersion,
            keymap: DefaultKeymap.make(),
            motion: .default,
            hud: .default,
            toolFallbackKeys: DefaultKeymap.defaultToolFallbackKeys,
            gridPointer: .rc003Default(),
            virtualKeyboard: .rc003Default(),
            toolPalette: .rc003Default(),
            appSwitcher: .rc003Default(),
            voiceTiming: .default
        )
    }

    /// Resolved display name for any built-in tool (user override if set, otherwise localized default).
    public func displayName(for toolID: ToolID) -> String {
        switch toolID {
        case .gridPointer: return gridPointer.displayName
        case .virtualKeyboard: return virtualKeyboard.displayName
        case .toolPalette: return toolPalette.displayName
        case .appSwitcher: return appSwitcher.displayName
        default: return toolID.displayName
        }
    }

    /// Resolved SF Symbol name for any built-in tool (user override if set, otherwise built-in default).
    public func iconName(for toolID: ToolID) -> String {
        switch toolID {
        case .gridPointer: return gridPointer.resolvedIcon
        case .virtualKeyboard: return virtualKeyboard.resolvedIcon
        case .toolPalette: return toolPalette.resolvedIcon
        case .appSwitcher: return appSwitcher.resolvedIcon
        default: return KeymoteIconCatalog.defaultToolIcon(for: toolID)
        }
    }

    /// Raw user-customized name override for a built-in tool (`nil` when using localized default).
    public func customToolName(for toolID: ToolID) -> String? {
        switch toolID {
        case .gridPointer: return gridPointer.name
        case .virtualKeyboard: return virtualKeyboard.name
        case .toolPalette: return toolPalette.name
        case .appSwitcher: return appSwitcher.name
        default: return nil
        }
    }

    /// Raw user-customized icon override for a built-in tool (`nil` when using built-in default).
    public func customToolIcon(for toolID: ToolID) -> String? {
        switch toolID {
        case .gridPointer: return gridPointer.icon
        case .virtualKeyboard: return virtualKeyboard.icon
        case .toolPalette: return toolPalette.icon
        case .appSwitcher: return appSwitcher.icon
        default: return nil
        }
    }

    /// Updates a built-in tool's custom display name and/or icon (normalizing empty/default values back to `nil`).
    public mutating func setToolName(_ rawName: String?, for toolID: ToolID) {
        let normalized = KeymoteIconCatalog.normalizedCustomToolName(rawName, for: toolID)
        switch toolID {
        case .gridPointer: gridPointer.name = normalized
        case .virtualKeyboard: virtualKeyboard.name = normalized
        case .toolPalette: toolPalette.name = normalized
        case .appSwitcher: appSwitcher.name = normalized
        default: break
        }
    }

    public mutating func setToolIcon(_ rawIcon: String?, for toolID: ToolID) {
        let normalized = KeymoteIconCatalog.normalizedCustomIcon(rawIcon, defaultIcon: KeymoteIconCatalog.defaultToolIcon(for: toolID))
        switch toolID {
        case .gridPointer: gridPointer.icon = normalized
        case .virtualKeyboard: virtualKeyboard.icon = normalized
        case .toolPalette: toolPalette.icon = normalized
        case .appSwitcher: appSwitcher.icon = normalized
        default: break
        }
    }

    /// Scans all layer bindings (including macro steps) and virtual keyboard cells for `OSAction.runCommand`.
    public func externalCommands() -> [CommandSpec] {
        var found: [CommandSpec] = []
        var seen = Set<CommandSpec>()

        func collect(from action: Action?) {
            guard let action else { return }
            switch action {
            case .os(.runCommand(let spec)):
                if seen.insert(spec).inserted {
                    found.append(spec)
                }
            case .macro(let macro):
                for step in macro.steps {
                    if case .os(.runCommand(let spec)) = step {
                        if seen.insert(spec).inserted {
                            found.append(spec)
                        }
                    }
                }
            case .engine, .input, .os:
                break
            }
        }

        for layerID in keymap.allOrderedLayerIDs {
            guard let layer = keymap.layers[layerID] else { continue }
            for key in layer.bindings.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
                guard let behavior = layer.bindings[key] else { continue }
                collect(from: behavior.tap)
                collect(from: behavior.doubleTap)
                switch behavior.hold {
                case .trigger(let action), .repeat(let action, _, _, _):
                    collect(from: action)
                case .continuous, nil:
                    break
                }
            }
        }

        for page in virtualKeyboard.pages {
            for cell in page.cells {
                if case .action(let action, _) = cell.kind {
                    collect(from: action)
                }
            }
        }

        for page in toolPalette.pages {
            for item in page.items {
                collect(from: item.action)
            }
        }

        return found
    }
}

public enum ProfileDiagnosticSeverity: String, Codable, Equatable, Hashable, Sendable {
    case error
    case warning
}

/// Structured field-level diagnostic returned by `ProfileCodec`, `ProfileMerger`, or `ProfileValidator`.
public struct ProfileDiagnostic: Codable, Equatable, Hashable, Sendable {
    public let severity: ProfileDiagnosticSeverity
    public let path: String
    public let message: String
    public let line: Int?
    public let column: Int?

    public init(
        severity: ProfileDiagnosticSeverity,
        path: String,
        message: String,
        line: Int? = nil,
        column: Int? = nil
    ) {
        self.severity = severity
        self.path = path
        self.message = message
        self.line = line
        self.column = column
    }

    public var formattedSummary: String {
        var prefix = path.isEmpty ? "" : "\(path): "
        if let line {
            if let column {
                prefix = L10n.tr("diag.locLineCol", line, column) + prefix
            } else {
                prefix = L10n.tr("diag.locLine", line) + prefix
            }
        }
        return prefix + message
    }
}

/// Complete output of decoding, merging, and validating an external JSONC configuration file.
public struct ProfileResolutionResult: Equatable, Sendable {
    public let profile: KeymoteProfile?
    public let diagnostics: [ProfileDiagnostic]

    public init(profile: KeymoteProfile?, diagnostics: [ProfileDiagnostic]) {
        self.profile = profile
        self.diagnostics = diagnostics
    }

    public var errors: [ProfileDiagnostic] {
        diagnostics.filter { $0.severity == .error }
    }

    public var warnings: [ProfileDiagnostic] {
        diagnostics.filter { $0.severity == .warning }
    }

    public var isValid: Bool {
        profile != nil && errors.isEmpty
    }
}
