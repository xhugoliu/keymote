import Foundation

/// Structural metadata inspected from an external `config.jsonc` source file.
/// Allows GUI editors to preserve `"extends": "none"` preference and warn/backup
/// before first overwrite of hand-written comments or `templates`.
public struct ConfigSourceMetadata: Codable, Equatable, Hashable, Sendable {
    public let hasComments: Bool
    public let hasTemplates: Bool
    public let usesExtendsNone: Bool
    public let usesAppRulesMode: Bool

    public init(
        hasComments: Bool = false,
        hasTemplates: Bool = false,
        usesExtendsNone: Bool = false,
        usesAppRulesMode: Bool = false
    ) {
        self.hasComments = hasComments
        self.hasTemplates = hasTemplates
        self.usesExtendsNone = usesExtendsNone
        self.usesAppRulesMode = usesAppRulesMode
    }

    public static let empty = ConfigSourceMetadata()

    /// True when the file contains hand-authored constructs (`//` comments, `/* ... */` blocks,
    /// `templates`, or `appRulesMode`) that GUI auto-formatting does not preserve verbatim.
    public var requiresOverwriteNotice: Bool {
        hasComments || hasTemplates || usesAppRulesMode
    }
}

public extension ProfileCodec {
    /// Inspects raw JSONC text for comments, `templates`, `extends: "none"`, and `appRulesMode`.
    static func inspectSourceMetadata(jsonc: String) -> ConfigSourceMetadata {
        let stripped = JSONCPreprocessor.strip(jsonc)
        var hasTemplates = false
        var usesExtendsNone = false
        var usesAppRulesMode = false

        if stripped.error == nil,
           let root = try? JSONSerialization.jsonObject(with: stripped.jsonData, options: []) as? [String: Any] {
            if let templates = root["templates"] as? [String: Any], !templates.isEmpty {
                hasTemplates = true
            }
            if let ext = root["extends"] as? String, ext == "none" {
                usesExtendsNone = true
            }
            if root["appRulesMode"] != nil {
                usesAppRulesMode = true
            }
        }

        return ConfigSourceMetadata(
            hasComments: stripped.hasComments,
            hasTemplates: hasTemplates,
            usesExtendsNone: usesExtendsNone,
            usesAppRulesMode: usesAppRulesMode
        )
    }
}

/// Lossless minimal incremental diff encoder that serializes a `KeymoteProfile` as an
/// `"extends": "builtin:default"` JSON override document (or full `"extends": "none"` document when requested).
///
/// Round-trip invariant:
/// `ProfileCodec.load(jsonc: try ProfilePatchEncoder.exportPatchJSON(profile: p)).profile == p`
public enum ProfilePatchEncoder {
    public static func exportPatchJSON(
        profile: KeymoteProfile,
        base: KeymoteProfile = .builtinDefault(),
        preserveFullExport: Bool = false
    ) throws -> String {
        if preserveFullExport {
            return try ProfileCodec.exportJSON(profile: profile)
        }

        var root: [String: Any] = [
            "$schema": "./\(ProfileCodec.schemaFilename)",
            "schemaVersion": profile.schemaVersion,
            "extends": "builtin:default",
        ]

        // 1. baseLayer
        if profile.keymap.baseLayerID != base.keymap.baseLayerID {
            root["baseLayer"] = profile.keymap.baseLayerID.rawValue
        }

        // 2. timing (per-field diff)
        let timingPatch = diffTiming(profile.keymap.timing, base: base.keymap.timing)
        if !timingPatch.isEmpty {
            root["timing"] = timingPatch
        }

        // 3. motion (per-field diff)
        let motionPatch = diffMotion(profile.motion, base: base.motion)
        if !motionPatch.isEmpty {
            root["motion"] = motionPatch
        }

        // 4. hud (per-field diff)
        if profile.hud.pillPosition != base.hud.pillPosition {
            root["hud"] = ["pillPosition": profile.hud.pillPosition.rawValue]
        }

        // 5. voice (per-field diff)
        let voicePatch = diffVoiceTiming(profile.voiceTiming, base: base.voiceTiming)
        if !voicePatch.isEmpty {
            root["voice"] = voicePatch
        }

        // 6. layers (compare against base after ProfileCodec's global motion propagation!)
        let effectiveBase = base.withPropagatedMotion(profile.motion)
        var deletedBaseLayers = Set<LayerID>()
        var layersPatch: [String: Any] = [:]

        for baseLayerID in effectiveBase.keymap.layers.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            if profile.keymap.layers[baseLayerID] == nil {
                layersPatch[baseLayerID.rawValue] = NSNull()
                deletedBaseLayers.insert(baseLayerID)
            }
        }

        for layerID in profile.keymap.allOrderedLayerIDs {
            guard let layer = profile.keymap.layers[layerID] else { continue }
            if let baseLayer = effectiveBase.keymap.layers[layerID] {
                var patchObj: [String: Any] = [:]
                if layer.name != baseLayer.name {
                    patchObj["name"] = layer.name
                }
                if layer.icon != baseLayer.icon {
                    patchObj["icon"] = layer.icon ?? NSNull()
                }
                if layer.accentHex != baseLayer.accentHex {
                    patchObj["accentHex"] = layer.accentHex ?? NSNull()
                }
                let bindingsPatch = diffBindings(
                    layer.bindings,
                    base: baseLayer.bindings,
                    defaultMotion: profile.motion
                )
                if !bindingsPatch.isEmpty {
                    patchObj["bindings"] = bindingsPatch
                }
                if !patchObj.isEmpty {
                    layersPatch[layerID.rawValue] = patchObj
                }
            } else {
                // Newly added custom layer
                var layerObj: [String: Any] = ["name": layer.name]
                if let icon = layer.icon, !icon.isEmpty {
                    layerObj["icon"] = icon
                }
                if let accent = layer.accentHex, !accent.isEmpty {
                    layerObj["accentHex"] = accent
                }
                var bindingsDict: [String: Any] = [:]
                for key in layer.bindings.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
                    guard let behavior = layer.bindings[key], !behavior.isEmpty else { continue }
                    bindingsDict[key.rawValue] = ProfileCodec.encodeKeyBehavior(behavior, defaultMotion: profile.motion)
                }
                layerObj["bindings"] = bindingsDict
                layersPatch[layerID.rawValue] = layerObj
            }
        }

        if !layersPatch.isEmpty {
            root["layers"] = layersPatch
        }

        // 7. layerOrder (accounting for ProfileCodec's auto-pruning of deleted built-in layers)
        let effectiveDefaultOrder = base.keymap.layerOrder.filter { !deletedBaseLayers.contains($0) }
        if profile.keymap.layerOrder != effectiveDefaultOrder {
            root["layerOrder"] = profile.keymap.layerOrder.map(\.rawValue)
        }

        // 8. appRules (accounting for ProfileCodec's auto-pruning of rules pointing to deleted built-in layers)
        let effectiveDefaultRules = base.keymap.appRules.filter { !deletedBaseLayers.contains($0.layerID) }
        if profile.keymap.appRules != effectiveDefaultRules {
            root["appRules"] = profile.keymap.appRules.map { rule -> [String: Any] in
                [
                    "bundleIDs": rule.bundleIDs,
                    "layer": rule.layerID.rawValue,
                ]
            }
        }

        // 9. toolFallbackKeys
        let fallbackPatch = diffToolFallbackKeys(profile.toolFallbackKeys, base: base.toolFallbackKeys)
        if !fallbackPatch.isEmpty {
            root["toolFallbackKeys"] = fallbackPatch
        }

        // 10. tools (gridPointer, virtualKeyboard, toolPalette & appSwitcher incremental diff + lossless passthrough)
        var toolsPatch: [String: Any] = [:]
        let gpPatch = diffGridPointer(profile.gridPointer, base: base.gridPointer)
        if !gpPatch.isEmpty {
            toolsPatch["gridPointer"] = gpPatch
        }
        let vkPatch = diffVirtualKeyboard(profile.virtualKeyboard, base: base.virtualKeyboard)
        if !vkPatch.isEmpty {
            toolsPatch["virtualKeyboard"] = vkPatch
        }
        let tpPatch = diffToolPalette(profile.toolPalette, base: base.toolPalette)
        if !tpPatch.isEmpty {
            toolsPatch["toolPalette"] = tpPatch
        }
        let asPatch = diffAppSwitcher(profile.appSwitcher, base: base.appSwitcher)
        if !asPatch.isEmpty {
            toolsPatch["appSwitcher"] = asPatch
        }
        if !toolsPatch.isEmpty {
            root["tools"] = toolsPatch
        }

        let data = try JSONSerialization.data(
            withJSONObject: root,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        return String(decoding: data, as: UTF8.self) + "\n"
    }

    // MARK: - Section Diff Helpers

    private static func diffTiming(_ current: TimingConfig, base: TimingConfig) -> [String: Any] {
        var obj: [String: Any] = [:]
        if current.holdMs != base.holdMs { obj["holdMs"] = current.holdMs }
        if current.doubleTapWindowMs != base.doubleTapWindowMs { obj["doubleTapWindowMs"] = current.doubleTapWindowMs }
        if current.repeatDelayMs != base.repeatDelayMs { obj["repeatDelayMs"] = current.repeatDelayMs }
        if current.repeatIntervalMs != base.repeatIntervalMs { obj["repeatIntervalMs"] = current.repeatIntervalMs }
        if current.transientTimeoutMs != base.transientTimeoutMs { obj["transientTimeoutMs"] = current.transientTimeoutMs }
        if current.prefixHintDelayMs != base.prefixHintDelayMs { obj["prefixHintDelayMs"] = current.prefixHintDelayMs }
        if current.overlayIdleTimeoutMs != base.overlayIdleTimeoutMs { obj["overlayIdleTimeoutMs"] = current.overlayIdleTimeoutMs }
        return obj
    }

    private static func diffMotion(_ current: MotionConfig, base: MotionConfig) -> [String: Any] {
        var obj: [String: Any] = [:]
        var pObj: [String: Any] = [:]
        if current.pointer.initialNudgePt != base.pointer.initialNudgePt { pObj["initialNudgePt"] = current.pointer.initialNudgePt }
        if current.pointer.startSpeedPtPerSec != base.pointer.startSpeedPtPerSec { pObj["startSpeedPtPerSec"] = current.pointer.startSpeedPtPerSec }
        if current.pointer.maxSpeedPtPerSec != base.pointer.maxSpeedPtPerSec { pObj["maxSpeedPtPerSec"] = current.pointer.maxSpeedPtPerSec }
        if current.pointer.rampDurationSec != base.pointer.rampDurationSec { pObj["rampDurationSec"] = current.pointer.rampDurationSec }
        if current.pointer.accelerationExponent != base.pointer.accelerationExponent { pObj["accelerationExponent"] = current.pointer.accelerationExponent }
        if !pObj.isEmpty { obj["pointer"] = pObj }

        var sObj: [String: Any] = [:]
        if current.scroll.initialNudgePx != base.scroll.initialNudgePx { sObj["initialNudgePx"] = current.scroll.initialNudgePx }
        if current.scroll.startSpeedPxPerSec != base.scroll.startSpeedPxPerSec { sObj["startSpeedPxPerSec"] = current.scroll.startSpeedPxPerSec }
        if current.scroll.maxSpeedPxPerSec != base.scroll.maxSpeedPxPerSec { sObj["maxSpeedPxPerSec"] = current.scroll.maxSpeedPxPerSec }
        if current.scroll.rampDurationSec != base.scroll.rampDurationSec { sObj["rampDurationSec"] = current.scroll.rampDurationSec }
        if current.scroll.accelerationExponent != base.scroll.accelerationExponent { sObj["accelerationExponent"] = current.scroll.accelerationExponent }
        if current.scroll.invertDirection != base.scroll.invertDirection { sObj["invertDirection"] = current.scroll.invertDirection }
        if !sObj.isEmpty { obj["scroll"] = sObj }

        return obj
    }

    private static func diffVoiceTiming(_ current: VoiceTimingConfig, base: VoiceTimingConfig) -> [String: Any] {
        var obj: [String: Any] = [:]
        if current.fallbackToSystemWhenUnavailable != base.fallbackToSystemWhenUnavailable {
            obj["fallbackToSystemWhenUnavailable"] = current.fallbackToSystemWhenUnavailable
        }
        if current.commitGraceMs != base.commitGraceMs { obj["commitGraceMs"] = current.commitGraceMs }
        if current.drainTimeoutMs != base.drainTimeoutMs { obj["drainTimeoutMs"] = current.drainTimeoutMs }
        if current.preRollMaxMs != base.preRollMaxMs { obj["preRollMaxMs"] = current.preRollMaxMs }
        return obj
    }

    private static func diffBindings(
        _ current: [KeyID: KeyBehavior],
        base: [KeyID: KeyBehavior],
        defaultMotion: MotionConfig
    ) -> [String: Any] {
        var obj: [String: Any] = [:]
        let allKeys = Set(current.keys).union(base.keys).sorted { $0.rawValue < $1.rawValue }
        for key in allKeys {
            let cur = current[key].flatMap { $0.isEmpty ? nil : $0 }
            let orig = base[key].flatMap { $0.isEmpty ? nil : $0 }
            if cur == orig { continue }
            if let cur {
                obj[key.rawValue] = ProfileCodec.encodeKeyBehavior(cur, defaultMotion: defaultMotion)
            } else {
                obj[key.rawValue] = NSNull()
            }
        }
        return obj
    }

    private static func diffToolFallbackKeys(
        _ current: [ToolID: Set<KeyID>],
        base: [ToolID: Set<KeyID>]
    ) -> [String: Any] {
        var obj: [String: Any] = [:]
        let allTools = Set(current.keys).union(base.keys).sorted { $0.rawValue < $1.rawValue }
        for tool in allTools {
            let curSet = current[tool] ?? []
            let baseSet = base[tool] ?? []
            if curSet != baseSet {
                obj[tool.rawValue] = curSet.map(\.rawValue).sorted()
            }
        }
        return obj
    }

    private static func diffGridPointer(_ current: GridPointerConfig, base: GridPointerConfig) -> [String: Any] {
        var obj: [String: Any] = [:]
        if current.name != base.name { obj["name"] = current.name ?? NSNull() }
        if current.icon != base.icon { obj["icon"] = current.icon ?? NSNull() }
        if current.levels != base.levels {
            obj["levels"] = current.levels.map(ProfileCodec.encodeGridLevelSpec)
        }
        if current.previewGroups != base.previewGroups { obj["previewGroups"] = current.previewGroups }
        if current.actionCycle != base.actionCycle { obj["actionCycle"] = current.actionCycle.map(\.rawValue) }
        if current.showGrid != base.showGrid { obj["showGrid"] = current.showGrid }
        if current.showDiagonals != base.showDiagonals { obj["showDiagonals"] = current.showDiagonals }
        if current.directClickKey != base.directClickKey { obj["directClickKey"] = current.directClickKey.rawValue }
        if current.directClickHoldCancelMs != base.directClickHoldCancelMs { obj["directClickHoldCancelMs"] = current.directClickHoldCancelMs }
        if current.undoKey != base.undoKey { obj["undoKey"] = current.undoKey.rawValue }
        if current.cancelKey != base.cancelKey { obj["cancelKey"] = current.cancelKey?.rawValue ?? NSNull() }
        if current.switchActionKey != base.switchActionKey { obj["switchActionKey"] = current.switchActionKey.rawValue }
        if current.nextActionAltKey != base.nextActionAltKey { obj["nextActionAltKey"] = current.nextActionAltKey?.rawValue ?? NSNull() }
        if current.prevActionAltKey != base.prevActionAltKey { obj["prevActionAltKey"] = current.prevActionAltKey?.rawValue ?? NSNull() }
        if current.nextMonitorKey != base.nextMonitorKey { obj["nextMonitorKey"] = current.nextMonitorKey.rawValue }
        return obj
    }

    private static func diffVirtualKeyboard(_ current: VirtualKeyboardConfig, base: VirtualKeyboardConfig) -> [String: Any] {
        var obj: [String: Any] = [:]
        if current.name != base.name { obj["name"] = current.name ?? NSNull() }
        if current.icon != base.icon { obj["icon"] = current.icon ?? NSNull() }
        if current.initialDockPosition != base.initialDockPosition { obj["initialDockPosition"] = current.initialDockPosition.rawValue }
        if current.initialRow != base.initialRow { obj["initialRow"] = current.initialRow }
        if current.initialCol != base.initialCol { obj["initialCol"] = current.initialCol }
        if current.directionHoldJumpMs != base.directionHoldJumpMs { obj["directionHoldJumpMs"] = current.directionHoldJumpMs }
        if current.okRepeatDelayMs != base.okRepeatDelayMs { obj["okRepeatDelayMs"] = current.okRepeatDelayMs }
        if current.okRepeatIntervalMs != base.okRepeatIntervalMs { obj["okRepeatIntervalMs"] = current.okRepeatIntervalMs }
        if current.physicalHoldMs != base.physicalHoldMs { obj["physicalHoldMs"] = current.physicalHoldMs }
        if current.closeHoldDockMs != base.closeHoldDockMs { obj["closeHoldDockMs"] = current.closeHoldDockMs }
        if current.closeKey != base.closeKey { obj["closeKey"] = current.closeKey.rawValue }
        if current.confirmKey != base.confirmKey { obj["confirmKey"] = current.confirmKey.rawValue }
        if current.backspaceKey != base.backspaceKey { obj["backspaceKey"] = current.backspaceKey.rawValue }
        if current.spaceKey != base.spaceKey { obj["spaceKey"] = current.spaceKey.rawValue }
        if current.returnKey != base.returnKey { obj["returnKey"] = current.returnKey.rawValue }
        if current.prevPageKey != base.prevPageKey { obj["prevPageKey"] = current.prevPageKey.rawValue }
        if current.nextPageKey != base.nextPageKey { obj["nextPageKey"] = current.nextPageKey.rawValue }
        if current.backHoldModifier != base.backHoldModifier { obj["backHoldModifier"] = KeyChordDSL.formatModifier(current.backHoldModifier) }
        if current.homeHoldModifier != base.homeHoldModifier { obj["homeHoldModifier"] = KeyChordDSL.formatModifier(current.homeHoldModifier) }
        if current.prevPageHoldModifier != base.prevPageHoldModifier { obj["prevPageHoldModifier"] = KeyChordDSL.formatModifier(current.prevPageHoldModifier) }
        if current.nextPageHoldModifier != base.nextPageHoldModifier { obj["nextPageHoldModifier"] = KeyChordDSL.formatModifier(current.nextPageHoldModifier) }

        if current.pages != base.pages {
            let baseByID = Dictionary(uniqueKeysWithValues: base.pages.map { ($0.id, $0) })
            let currentByID = Dictionary(uniqueKeysWithValues: current.pages.map { ($0.id, $0) })

            var pagesMap: [String: Any] = [:]
            var deletedIDs = Set<String>()
            var addedIDs: [String] = []

            for basePage in base.pages where currentByID[basePage.id] == nil {
                pagesMap[basePage.id] = NSNull()
                deletedIDs.insert(basePage.id)
            }

            for page in current.pages {
                if let basePage = baseByID[page.id] {
                    if page == basePage { continue }
                    if page.rows == basePage.rows && page.cols == basePage.cols {
                        var patchPage: [String: Any] = [:]
                        if page.name != basePage.name {
                            patchPage["name"] = page.name
                        }
                        var cellPatches: [String: Any] = [:]
                        for r in 0..<page.rows {
                            for c in 0..<page.cols {
                                let idx = r * page.cols + c
                                let curCell = idx < page.cells.count ? page.cells[idx] : .empty
                                let origCell = idx < basePage.cells.count ? basePage.cells[idx] : .empty
                                if curCell != origCell {
                                    cellPatches["r\(r)c\(c)"] = ProfileCodec.encodeVirtualKeyboardCell(curCell)
                                }
                            }
                        }
                        if !cellPatches.isEmpty {
                            patchPage["cells"] = cellPatches
                        }
                        if !patchPage.isEmpty {
                            pagesMap[page.id] = patchPage
                        }
                    } else {
                        var fullPage = ProfileCodec.encodeVirtualKeyboardPage(page)
                        fullPage.removeValue(forKey: "id")
                        fullPage["replace"] = true
                        pagesMap[page.id] = fullPage
                    }
                } else {
                    addedIDs.append(page.id)
                    var fullPage = ProfileCodec.encodeVirtualKeyboardPage(page)
                    fullPage.removeValue(forKey: "id")
                    pagesMap[page.id] = fullPage
                }
            }

            if !pagesMap.isEmpty {
                obj["pages"] = pagesMap
            }

            // `ProfileCodec` preserves base order minus deleted, then appends newly added keys in sorted ID order.
            let expectedOrder = base.pages.map(\.id).filter { !deletedIDs.contains($0) } + addedIDs.sorted()
            let actualOrder = current.pages.map(\.id)
            if actualOrder != expectedOrder {
                obj["pageOrder"] = actualOrder
            }
        }

        return obj
    }

    private static func diffToolPalette(_ current: ToolPaletteConfig, base: ToolPaletteConfig) -> [String: Any] {
        var obj: [String: Any] = [:]
        if current.name != base.name { obj["name"] = current.name ?? NSNull() }
        if current.icon != base.icon { obj["icon"] = current.icon ?? NSNull() }
        if current.rememberLastSelection != base.rememberLastSelection { obj["rememberLastSelection"] = current.rememberLastSelection }
        if current.confirmKey != base.confirmKey { obj["confirmKey"] = current.confirmKey.rawValue }
        if current.keepOpenTriggerKey != base.keepOpenTriggerKey { obj["keepOpenTriggerKey"] = current.keepOpenTriggerKey?.rawValue ?? NSNull() }
        if current.closeKey != base.closeKey { obj["closeKey"] = current.closeKey.rawValue }
        if current.altCloseKey != base.altCloseKey { obj["altCloseKey"] = current.altCloseKey?.rawValue ?? NSNull() }
        if current.prevPageKey != base.prevPageKey { obj["prevPageKey"] = current.prevPageKey.rawValue }
        if current.nextPageKey != base.nextPageKey { obj["nextPageKey"] = current.nextPageKey.rawValue }
        if current.nextMonitorKey != base.nextMonitorKey { obj["nextMonitorKey"] = current.nextMonitorKey.rawValue }
        if current.repeatDelayMs != base.repeatDelayMs { obj["repeatDelayMs"] = current.repeatDelayMs }
        if current.repeatIntervalMs != base.repeatIntervalMs { obj["repeatIntervalMs"] = current.repeatIntervalMs }

        if current.pages != base.pages {
            let baseByID = Dictionary(uniqueKeysWithValues: base.pages.map { ($0.id, $0) })
            let currentByID = Dictionary(uniqueKeysWithValues: current.pages.map { ($0.id, $0) })

            var pagesMap: [String: Any] = [:]
            var deletedIDs = Set<String>()
            var addedIDs: [String] = []

            for basePage in base.pages where currentByID[basePage.id] == nil {
                pagesMap[basePage.id] = NSNull()
                deletedIDs.insert(basePage.id)
            }

            for page in current.pages {
                if let basePage = baseByID[page.id] {
                    if page == basePage { continue }
                    var patchPage: [String: Any] = [:]
                    if page.name != basePage.name { patchPage["name"] = page.name }
                    if page.columns != basePage.columns { patchPage["columns"] = page.columns }
                    if page.items != basePage.items {
                        patchPage["items"] = page.items.map(ProfileCodec.encodeToolPaletteItem)
                    }
                    if !patchPage.isEmpty {
                        pagesMap[page.id] = patchPage
                    }
                } else {
                    addedIDs.append(page.id)
                    var fullPage = ProfileCodec.encodeToolPalettePage(page)
                    fullPage.removeValue(forKey: "id")
                    pagesMap[page.id] = fullPage
                }
            }

            if !pagesMap.isEmpty {
                obj["pages"] = pagesMap
            }

            let expectedOrder = base.pages.map(\.id).filter { !deletedIDs.contains($0) } + addedIDs.sorted()
            let actualOrder = current.pages.map(\.id)
            if actualOrder != expectedOrder {
                obj["pageOrder"] = actualOrder
            }
        }

        return obj
    }

    private static func diffAppSwitcher(_ current: AppSwitcherConfig, base: AppSwitcherConfig) -> [String: Any] {
        var obj: [String: Any] = [:]
        if current.name != base.name { obj["name"] = current.name ?? NSNull() }
        if current.icon != base.icon { obj["icon"] = current.icon ?? NSNull() }
        if current.repeatDelayMs != base.repeatDelayMs { obj["repeatDelayMs"] = current.repeatDelayMs }
        if current.repeatIntervalMs != base.repeatIntervalMs { obj["repeatIntervalMs"] = current.repeatIntervalMs }
        return obj
    }
}
