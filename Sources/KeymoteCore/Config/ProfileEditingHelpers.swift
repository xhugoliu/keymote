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
        for page in toolPalette.pages {
            for item in page.items where Self.actionReferencesLayer(item.action, target: layerID) {
                refs.append(L10n.tr("ref.paletteItem", page.displayName, item.displayTitle))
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

        for pIdx in toolPalette.pages.indices {
            var items = toolPalette.pages[pIdx].items
            items.removeAll { Self.actionReferencesLayer($0.action, target: layerID) }
            if items.isEmpty && !toolPalette.pages[pIdx].items.isEmpty {
                items = [
                    ToolPaletteItem(
                        id: "fallback_base",
                        title: "Base Layer",
                        action: .engine(.resetLayer),
                        dismissAfterTrigger: true
                    )
                ]
            }
            toolPalette.pages[pIdx].items = items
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

        for pIdx in toolPalette.pages.indices {
            for iIdx in toolPalette.pages[pIdx].items.indices {
                let currentAction = toolPalette.pages[pIdx].items[iIdx].action
                let rewritten = Self.rewritingLayerReference(currentAction, from: oldID, to: cleanNewID)
                if rewritten != currentAction {
                    toolPalette.pages[pIdx].items[iIdx].action = rewritten
                }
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

// MARK: - Grid Pointer Visual Editing Helpers

public extension GridStageSpec {
    /// Preferred RC003 physical key order when expanding a Grid Pointer stage without key collisions.
    static let preferredStageKeyOrder: [KeyID] = [
        .up, .right, .left, .down,
        .ok, .back, .home, .menu,
        .volUp, .volDown, .tv, .voice, .power,
    ]

    /// Default directional arrow glyphs for common small grid topologies.
    static func defaultLabel(for key: KeyID, index: Int) -> String {
        switch key {
        case .up: return "↑"
        case .right: return "→"
        case .left: return "←"
        case .down: return "↓"
        default: return "\(index + 1)"
        }
    }

    /// Resizes a stage to `newRows × newCols` (preserving existing cells by `(row, col)` where possible),
    /// automatically assigning unused RC003 physical keys and labels so `ProfileValidator` stays clean.
    func resized(rows newRows: Int, cols newCols: Int) -> GridStageSpec {
        let clampedRows = max(1, min(newRows, 13))
        let clampedCols = max(1, min(newCols, 13))
        let targetCount = clampedRows * clampedCols

        var newKeys: [KeyID?] = Array(repeating: nil, count: targetCount)
        var newLabels: [String?] = Array(repeating: nil, count: targetCount)
        var usedKeys = Set<KeyID>()

        for r in 0..<min(rows, clampedRows) {
            for c in 0..<min(cols, clampedCols) {
                let oldIdx = r * cols + c
                let newIdx = r * clampedCols + c
                if oldIdx < keys.count {
                    let k = keys[oldIdx]
                    if usedKeys.insert(k).inserted {
                        newKeys[newIdx] = k
                    }
                }
                if oldIdx < labels.count {
                    newLabels[newIdx] = labels[oldIdx]
                }
            }
        }

        let candidatePool = Self.preferredStageKeyOrder
        var finalKeys: [KeyID] = []
        var finalLabels: [String] = []
        finalKeys.reserveCapacity(targetCount)
        finalLabels.reserveCapacity(targetCount)

        for idx in 0..<targetCount {
            let assignedKey: KeyID
            if let existing = newKeys[idx] {
                assignedKey = existing
            } else if let unused = candidatePool.first(where: { !usedKeys.contains($0) }) {
                usedKeys.insert(unused)
                assignedKey = unused
            } else {
                let synthetic = KeyID("key\(idx + 1)")
                usedKeys.insert(synthetic)
                assignedKey = synthetic
            }

            let assignedLabel: String
            if let existingLabel = newLabels[idx], !existingLabel.isEmpty {
                assignedLabel = existingLabel
            } else {
                assignedLabel = Self.defaultLabel(for: assignedKey, index: idx)
            }

            finalKeys.append(assignedKey)
            finalLabels.append(assignedLabel)
        }

        return GridStageSpec(rows: clampedRows, cols: clampedCols, keys: finalKeys, labels: finalLabels)
    }
}

public extension GridPointerConfig {
    /// Standard 2×2 quadtree stage (`↑ / → / ← / ↓`).
    static var defaultQuadStage: GridStageSpec {
        GridStageSpec(rows: 2, cols: 2, keys: [.up, .right, .left, .down], labels: ["↑", "→", "←", "↓"])
    }

    /// Standard 2-stage `4×4` combo level: Stage 0 picks column (`← ↑ → ↓`), Stage 1 picks row (`↑ → ← ↓`).
    static var defaultComboLevel: GridLevelSpec {
        .combo(
            stage0: GridStageSpec(rows: 1, cols: 4, keys: [.left, .up, .right, .down], labels: ["←", "↑", "→", "↓"]),
            stage1: GridStageSpec(rows: 4, cols: 1, keys: [.up, .right, .left, .down], labels: ["↑", "→", "←", "↓"])
        )
    }

    /// Fast 4-level `2×2` quadtree preset (`2 + 2` preview groups -> `16×16` = 1/256 precision).
    static func fast4LevelPreset() -> GridPointerConfig {
        var cfg = rc003Default()
        cfg.levels = Array(repeating: .single(defaultQuadStage), count: 4)
        cfg.previewGroups = [2, 2]
        return cfg
    }

    /// High-precision 8-level `2×2` quadtree preset (`3 + 3 + 2` preview groups -> `256×256` = 1/65,536 precision).
    static func precision8LevelPreset() -> GridPointerConfig {
        var cfg = rc003Default()
        cfg.levels = Array(repeating: .single(defaultQuadStage), count: 8)
        cfg.previewGroups = [3, 3, 2]
        return cfg
    }

    /// 3-level `4×4` combo preset (`stage0` column + `stage1` row -> `64×64` = 1/4,096 precision in 3 combo steps).
    static func combo4x4Preset() -> GridPointerConfig {
        var cfg = rc003Default()
        cfg.levels = Array(repeating: defaultComboLevel, count: 3)
        cfg.previewGroups = []
        return cfg
    }

    /// Total horizontal and vertical subdivision count across all configured levels (capped against Int overflow).
    var totalSubdivisionResolution: (cols: Int, rows: Int) {
        var cols = 1
        var rows = 1
        let cap = 1_000_000
        for level in levels {
            switch level {
            case .single(let spec):
                cols = min(cap, cols * max(1, spec.cols))
                rows = min(cap, rows * max(1, spec.rows))
            case .combo(let s0, let s1):
                cols = min(cap, cols * max(1, s0.cols) * max(1, s1.cols))
                rows = min(cap, rows * max(1, s0.rows) * max(1, s1.rows))
            }
        }
        return (cols, rows)
    }

    /// Computes balanced preview group sizes summing to `levels.count` (at most 3 consecutive single levels per group).
    static func balancedPreviewGroups(for levelCount: Int) -> [Int] {
        guard levelCount > 0 else { return [] }
        switch levelCount {
        case 1: return [1]
        case 2: return [2]
        case 3: return [3]
        case 4: return [2, 2]
        case 5: return [3, 2]
        case 6: return [3, 2, 1]
        default:
            var remaining = levelCount
            var groups: [Int] = []
            while remaining > 0 {
                if remaining >= 3 {
                    groups.append(3)
                    remaining -= 3
                } else {
                    groups.append(remaining)
                    remaining = 0
                }
            }
            return groups
        }
    }
}

// MARK: - Virtual Keyboard Visual Editing Helpers

public extension VirtualKeyboardPageSpec {
    /// Localized display name matching built-in pages dynamically while passing user-customized names verbatim.
    var displayName: String {
        VirtualKeyboardLocalization.displayPageName(id: id, rawName: name)
    }

    /// Returns a copy with `(row, col)` replaced by `cell`.
    func updatingCell(row: Int, col: Int, to cell: VirtualKeyboardCell) -> VirtualKeyboardPageSpec {
        guard row >= 0, row < rows, col >= 0, col < cols else { return self }
        var nextCells = cells
        let expected = rows * cols
        if nextCells.count < expected {
            nextCells.append(contentsOf: Array(repeating: .empty, count: expected - nextCells.count))
        }
        nextCells[row * cols + col] = cell
        return VirtualKeyboardPageSpec(id: id, name: name, rows: rows, cols: cols, cells: nextCells)
    }

    /// Resizes the page grid to `newRows × newCols`, preserving existing cells by `(row, col)` coordinates
    /// and padding newly created slots with `.empty`.
    func resized(rows newRows: Int, cols newCols: Int) -> VirtualKeyboardPageSpec {
        let clampedRows = max(1, min(newRows, 8))
        let clampedCols = max(1, min(newCols, 16))
        var nextCells = Array(repeating: VirtualKeyboardCell.empty, count: clampedRows * clampedCols)
        for r in 0..<min(rows, clampedRows) {
            for c in 0..<min(cols, clampedCols) {
                let oldIdx = r * cols + c
                if oldIdx < cells.count {
                    nextCells[r * clampedCols + c] = cells[oldIdx]
                }
            }
        }
        return VirtualKeyboardPageSpec(id: id, name: name, rows: clampedRows, cols: clampedCols, cells: nextCells)
    }

    /// Returns a copy whose bottom row is set to `VirtualKeyboardConfig.sharedModifierRow` (requires `cols == 10`).
    func applyingSharedModifierRow() -> VirtualKeyboardPageSpec {
        guard cols == VirtualKeyboardConfig.sharedModifierRow.count, rows >= 1 else { return self }
        var nextCells = cells
        let expected = rows * cols
        if nextCells.count < expected {
            nextCells.append(contentsOf: Array(repeating: .empty, count: expected - nextCells.count))
        }
        let startIdx = (rows - 1) * cols
        for c in 0..<cols {
            nextCells[startIdx + c] = VirtualKeyboardConfig.sharedModifierRow[c]
        }
        return VirtualKeyboardPageSpec(id: id, name: name, rows: rows, cols: cols, cells: nextCells)
    }
}

public extension VirtualKeyboardConfig {
    /// Generates a unique URL/JSON-safe page ID slug from a user-friendly page name.
    func nextAvailablePageID(suggestedName: String) -> String {
        let asciiSlug = suggestedName
            .lowercased()
            .unicodeScalars
            .map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }
            .joined()
            .replacingOccurrences(of: "_+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))

        let existing = Set(pages.map(\.id))
        let prefix = asciiSlug.isEmpty ? "page" : asciiSlug
        if !existing.contains(prefix) {
            return prefix
        }
        var idx = 2
        while existing.contains("\(prefix)_\(idx)") {
            idx += 1
        }
        return "\(prefix)_\(idx)"
    }

    /// Clamps `initialRow` and `initialCol` to the first page's valid bounds so edits never trigger out-of-range errors.
    mutating func clampInitialCursor() {
        guard let first = pages.first else {
            initialRow = 0
            initialCol = 0
            return
        }
        initialRow = max(0, min(initialRow, max(0, first.rows - 1)))
        initialCol = max(0, min(initialCol, max(0, first.cols - 1)))
    }

    /// Looks up the built-in default specification for `pageID` (if it is one of the 5 stock pages).
    static func builtinPage(id: String) -> VirtualKeyboardPageSpec? {
        rc003Default().pages.first { $0.id == id }
    }
}

// MARK: - Tool Palette Visual Editing Helpers

public extension ToolPaletteConfig {
    /// Generates a unique slug page ID from a user-friendly page name.
    func nextAvailablePageID(suggestedName: String) -> String {
        let asciiSlug = suggestedName
            .lowercased()
            .unicodeScalars
            .map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }
            .joined()
            .replacingOccurrences(of: "_+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))

        let existing = Set(pages.map(\.id))
        let prefix = asciiSlug.isEmpty ? "group" : asciiSlug
        if !existing.contains(prefix) {
            return prefix
        }
        var idx = 2
        while existing.contains("\(prefix)_\(idx)") {
            idx += 1
        }
        return "\(prefix)_\(idx)"
    }

    /// Looks up the built-in default page specification by ID.
    static func builtinPage(id: String) -> ToolPalettePageSpec? {
        rc003Default().pages.first { $0.id == id }
    }
}

public extension ToolPalettePageSpec {
    /// Generates a unique slug item ID within this page.
    func nextAvailableItemID(suggestedTitle: String) -> String {
        let asciiSlug = suggestedTitle
            .lowercased()
            .unicodeScalars
            .map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }
            .joined()
            .replacingOccurrences(of: "_+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))

        let existing = Set(items.map(\.id))
        let prefix = asciiSlug.isEmpty ? "item" : asciiSlug
        if !existing.contains(prefix) {
            return prefix
        }
        var idx = 2
        while existing.contains("\(prefix)_\(idx)") {
            idx += 1
        }
        return "\(prefix)_\(idx)"
    }
}
