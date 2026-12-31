import Foundation

/// Pure-Foundation domain editing & diagnostic helpers for GUI configuration editors.
public extension KeymoteProfile {
    /// Returns a copy where inherited built-in `.default` pointer/scroll profiles are propagated
    /// to `targetMotion` (matching `ProfileCodec.load` semantics before user overrides).
    func withPropagatedMotion(_ targetMotion: MotionConfig) -> KeymoteProfile {
        guard targetMotion != .default else { return self }
        var copy = self
        for (layerID, var layer) in copy.keymap.layers {
            for (key, var behavior) in layer.bindings {
                if case .continuous(let continuous) = behavior.hold {
                    switch continuous {
                    case .movePointer(let dir, let p) where p == .default:
                        behavior.hold = .continuous(.movePointer(dir, profile: targetMotion.pointer))
                    case .smoothScroll(let dir, let s) where s == .default:
                        behavior.hold = .continuous(.smoothScroll(dir, profile: targetMotion.scroll))
                    default:
                        break
                    }
                    layer.bindings[key] = behavior
                }
            }
            copy.keymap.layers[layerID] = layer
        }
        return copy
    }

    /// Updates global `motion` while migrating all bindings that currently match the previous global
    /// motion curve so they continue inheriting global speed instead of freezing as per-key overrides.
    mutating func updateGlobalMotion(_ newMotion: MotionConfig) {
        let oldMotion = motion
        motion = newMotion
        guard oldMotion != newMotion else { return }

        for (layerID, var layer) in keymap.layers {
            var changed = false
            for (key, var behavior) in layer.bindings {
                guard case .continuous(let continuous) = behavior.hold else { continue }
                switch continuous {
                case .movePointer(let dir, let p) where p == oldMotion.pointer:
                    behavior.hold = .continuous(.movePointer(dir, profile: newMotion.pointer))
                    layer.bindings[key] = behavior
                    changed = true
                case .smoothScroll(let dir, let s) where s == oldMotion.scroll:
                    behavior.hold = .continuous(.smoothScroll(dir, profile: newMotion.scroll))
                    layer.bindings[key] = behavior
                    changed = true
                default:
                    break
                }
            }
            if changed {
                keymap.layers[layerID] = layer
            }
        }
    }

    /// Generates a unique `LayerID` slug from a user-friendly display name.
    func nextAvailableLayerID(suggestedName: String) -> LayerID {
        let asciiSlug = suggestedName
            .lowercased()
            .unicodeScalars
            .map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }
            .joined()
            .replacingOccurrences(of: "_+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))

        let prefix = asciiSlug.isEmpty ? "layer" : asciiSlug
        if keymap.layers[LayerID(prefix)] == nil {
            return LayerID(prefix)
        }
        var idx = 2
        while keymap.layers[LayerID("\(prefix)_\(idx)")] != nil {
            idx += 1
        }
        return LayerID("\(prefix)_\(idx)")
    }

    /// Lists human-readable reference locations pointing to `layerID` (for delete confirmation).
    func referencesToLayer(_ layerID: LayerID) -> [String] {
        var refs: [String] = []
        for (idx, rule) in keymap.appRules.enumerated() where rule.layerID == layerID {
            refs.append(L10n.tr("ref.appRule", idx + 1, rule.bundleIDs.count))
        }
        for otherID in keymap.allOrderedLayerIDs where otherID != layerID {
            guard let layer = keymap.layers[otherID] else { continue }
            for key in layer.bindings.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
                guard let behavior = layer.bindings[key] else { continue }
                let keyLabel = key.localizedShortLabel
                if Self.actionReferencesLayer(behavior.tap, target: layerID) {
                    refs.append(L10n.tr("ref.layerTap", layer.displayName, keyLabel))
                }
                if Self.actionReferencesLayer(behavior.doubleTap, target: layerID) {
                    refs.append(L10n.tr("ref.layerDoubleTap", layer.displayName, keyLabel))
                }
                switch behavior.hold {
                case .trigger(let action), .repeat(let action, _, _, _):
                    if Self.actionReferencesLayer(action, target: layerID) {
                        refs.append(L10n.tr("ref.layerHold", layer.displayName, keyLabel))
                    }
                case .continuous, nil:
                    break
                }
            }
        }
        for page in virtualKeyboard.pages {
            let pageDisplay = VirtualKeyboardLocalization.displayPageName(id: page.id, rawName: page.name)
            for cell in page.cells {
                if case .action(let action, _) = cell.kind,
                   Self.actionReferencesLayer(action, target: layerID) {
                    refs.append(L10n.tr("ref.vkCell", pageDisplay, cell.displayLabel(shiftActive: false)))
                }
            }
        }
        return refs
    }

    /// Deletes `layerID` (refuses to delete `baseLayerID`). When `cascadeCleanup` is true, removes
    /// app rules and binding actions targeting the deleted layer so validation stays clean.
    @discardableResult
    mutating func deleteLayer(_ layerID: LayerID, cascadeCleanup: Bool = true) -> Bool {
        guard layerID != keymap.baseLayerID, keymap.layers[layerID] != nil else { return false }
        keymap.layers.removeValue(forKey: layerID)
        keymap.layerOrder.removeAll { $0 == layerID }

        guard cascadeCleanup else { return true }
        keymap.appRules.removeAll { $0.layerID == layerID }

        for otherID in Array(keymap.layers.keys) {
            guard var layer = keymap.layers[otherID] else { continue }
            for key in Array(layer.bindings.keys) {
                guard var behavior = layer.bindings[key] else { continue }
                if Self.actionReferencesLayer(behavior.tap, target: layerID) {
                    behavior.tap = nil
                }
                if Self.actionReferencesLayer(behavior.doubleTap, target: layerID) {
                    behavior.doubleTap = nil
                }
                switch behavior.hold {
                case .trigger(let action) where Self.actionReferencesLayer(action, target: layerID):
                    behavior.hold = nil
                case .repeat(let action, _, _, _) where Self.actionReferencesLayer(action, target: layerID):
                    behavior.hold = nil
                default:
                    break
                }
                if behavior.isEmpty {
                    layer.bindings.removeValue(forKey: key)
                } else {
                    layer.bindings[key] = behavior
                }
            }
            keymap.layers[otherID] = layer
        }

        for pIdx in virtualKeyboard.pages.indices {
            var cells = virtualKeyboard.pages[pIdx].cells
            var modified = false
            for cIdx in cells.indices {
                if case .action(let action, _) = cells[cIdx].kind,
                   Self.actionReferencesLayer(action, target: layerID) {
                    cells[cIdx] = .empty
                    modified = true
                }
            }
            if modified {
                let page = virtualKeyboard.pages[pIdx]
                virtualKeyboard.pages[pIdx] = VirtualKeyboardPageSpec(
                    id: page.id,
                    name: page.name,
                    rows: page.rows,
                    cols: page.cols,
                    cells: cells
                )
            }
        }
        return true
    }

    /// Atomically renames a layer ID and cascades all references across layers, rules, and OSK cells.
    @discardableResult
    mutating func renameLayerID(from oldID: LayerID, to newID: LayerID) -> Bool {
        let trimmed = newID.rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let cleanNewID = LayerID(trimmed)
        guard oldID != cleanNewID,
              let oldLayer = keymap.layers[oldID],
              keymap.layers[cleanNewID] == nil else {
            return false
        }

        keymap.layers.removeValue(forKey: oldID)
        keymap.layers[cleanNewID] = Layer(
            id: cleanNewID,
            name: oldLayer.name,
            accentHex: oldLayer.accentHex,
            bindings: oldLayer.bindings
        )

        if keymap.baseLayerID == oldID {
            keymap.baseLayerID = cleanNewID
        }
        keymap.layerOrder = keymap.layerOrder.map { $0 == oldID ? cleanNewID : $0 }
        keymap.appRules = keymap.appRules.map { rule in
            rule.layerID == oldID ? AppLayerRule(bundleIDs: rule.bundleIDs, layerID: cleanNewID) : rule
        }

        for layerID in Array(keymap.layers.keys) {
            guard var layer = keymap.layers[layerID] else { continue }
            for key in Array(layer.bindings.keys) {
                guard var behavior = layer.bindings[key] else { continue }
                behavior.tap = behavior.tap.map { Self.rewritingLayerReference($0, from: oldID, to: cleanNewID) }
                behavior.doubleTap = behavior.doubleTap.map { Self.rewritingLayerReference($0, from: oldID, to: cleanNewID) }
                switch behavior.hold {
                case .trigger(let action):
                    behavior.hold = .trigger(Self.rewritingLayerReference(action, from: oldID, to: cleanNewID))
                case .repeat(let action, let fod, let delayMs, let intervalMs):
                    behavior.hold = .repeat(
                        Self.rewritingLayerReference(action, from: oldID, to: cleanNewID),
                        fireOnDown: fod,
                        delayMs: delayMs,
                        intervalMs: intervalMs
                    )
                case .continuous, nil:
                    break
                }
                layer.bindings[key] = behavior
            }
            keymap.layers[layerID] = layer
        }

        for pIdx in virtualKeyboard.pages.indices {
            var cells = virtualKeyboard.pages[pIdx].cells
            var modified = false
            for cIdx in cells.indices {
                if case .action(let action, let absorbs) = cells[cIdx].kind {
                    let rewritten = Self.rewritingLayerReference(action, from: oldID, to: cleanNewID)
                    if rewritten != action {
                        let oldCell = cells[cIdx]
                        cells[cIdx] = VirtualKeyboardCell(
                            label: oldCell.label,
                            shiftedLabel: oldCell.shiftedLabel,
                            chineseLabel: oldCell.chineseLabel,
                            chineseShiftedLabel: oldCell.chineseShiftedLabel,
                            kind: .action(rewritten, absorbsModifiers: absorbs)
                        )
                        modified = true
                    }
                }
            }
            if modified {
                let page = virtualKeyboard.pages[pIdx]
                virtualKeyboard.pages[pIdx] = VirtualKeyboardPageSpec(
                    id: page.id,
                    name: page.name,
                    rows: page.rows,
                    cols: page.cols,
                    cells: cells
                )
            }
        }
        return true
    }

    /// Applies one unified `KeyBehavior` to the `.voice` key across every layer (Voice Hotkey Wizard).
    mutating func applyVoiceKeyBindingToAllLayers(_ behavior: KeyBehavior) {
        for layerID in Array(keymap.layers.keys) {
            guard var layer = keymap.layers[layerID] else { continue }
            if behavior.isEmpty {
                layer.bindings.removeValue(forKey: .voice)
            } else {
                layer.bindings[.voice] = behavior
            }
            keymap.layers[layerID] = layer
        }
    }

    /// Copies a single key's binding from `sourceLayerID` into one or more target layers.
    mutating func copyKeyBehavior(from sourceLayerID: LayerID, key: KeyID, to targetLayerIDs: [LayerID]) {
        guard let sourceLayer = keymap.layers[sourceLayerID] else { return }
        let behavior = sourceLayer.bindings[key]
        for targetID in targetLayerIDs where targetID != sourceLayerID {
            guard var targetLayer = keymap.layers[targetID] else { continue }
            if let behavior, !behavior.isEmpty {
                targetLayer.bindings[key] = behavior
            } else {
                targetLayer.bindings.removeValue(forKey: key)
            }
            keymap.layers[targetID] = targetLayer
        }
    }

    private static func actionReferencesLayer(_ action: Action?, target: LayerID) -> Bool {
        guard let action else { return false }
        switch action {
        case .engine(.setLayer(let id)),
             .engine(.toggleLayer(let id)),
             .engine(.pushTransient(let id, _)):
            return id == target
        default:
            return false
        }
    }

    private static func rewritingLayerReference(_ action: Action, from oldID: LayerID, to newID: LayerID) -> Action {
        switch action {
        case .engine(.setLayer(let id)) where id == oldID:
            return .engine(.setLayer(newID))
        case .engine(.toggleLayer(let id)) where id == oldID:
            return .engine(.toggleLayer(newID))
        case .engine(.pushTransient(let id, let timeout)) where id == oldID:
            return .engine(.pushTransient(newID, timeoutMs: timeout))
        default:
            return action
        }
    }
}

public extension KeyBehavior {
    /// Human-readable 1KRO disambiguation latency summary mirroring `KeymoteEngine`'s exact dispatch paths.
    func latencySummary(globalTiming: TimingConfig) -> String {
        let effHoldMs = timing?.holdMs ?? globalTiming.holdMs
        let effDoubleTapMs = timing?.doubleTapWindowMs ?? globalTiming.doubleTapWindowMs

        if isEmpty {
            return L10n.tr("latency.unbound")
        }

        let hasTap = (tap != nil)
        let hasDoubleTap = (doubleTap != nil)
        let hasHold = (hold != nil)

        if hasTap && !hasDoubleTap && !hasHold {
            return L10n.tr("latency.tapInstant")
        }

        if !hasTap && !hasDoubleTap, let hold {
            switch hold {
            case .continuous:
                return L10n.tr("latency.continuousInstant")
            case .repeat(_, let fireOnDown, let delayMs, let intervalMs):
                let d = delayMs ?? globalTiming.repeatDelayMs
                let iv = intervalMs ?? globalTiming.repeatIntervalMs
                return fireOnDown
                    ? L10n.tr("latency.repeatInstant", d, iv)
                    : L10n.tr("latency.repeatDelayed", d, iv)
            case .trigger:
                return L10n.tr("latency.holdOnly", effHoldMs)
            }
        }

        if hasTap && !hasDoubleTap && hasHold {
            return L10n.tr("latency.tapAndHold", effHoldMs)
        }

        if hasDoubleTap {
            var parts: [String] = []
            if hasTap {
                parts.append(L10n.tr("latency.tapWaitsDouble", effDoubleTapMs))
            } else {
                parts.append(L10n.tr("latency.doubleOnly", effDoubleTapMs))
            }
            if hasHold {
                parts.append(L10n.tr("latency.holdAfter", effHoldMs))
            }
            return parts.joined(separator: L10n.tr("latency.joiner"))
        }

        return L10n.tr("latency.holdOnly", effHoldMs)
    }
}
