import Foundation

/// Pure semantic validator for resolved `KeymoteProfile` instances.
/// Produces field-path-addressed `.error` (blocking) and `.warning` (non-blocking) diagnostics.
public enum ProfileValidator {
    public static func validate(
        profile: KeymoteProfile,
        allowExternalCommands: Bool = true
    ) -> [ProfileDiagnostic] {
        var diagnostics: [ProfileDiagnostic] = []

        // 1. Schema version
        if profile.schemaVersion != KeymoteProfile.currentSchemaVersion {
            diagnostics.append(ProfileDiagnostic(
                severity: .error,
                path: "schemaVersion",
                message: L10n.tr("diag.val.unsupportedSchemaVersion", profile.schemaVersion, KeymoteProfile.currentSchemaVersion)
            ))
        }

        // 2. Base layer & layer references
        let layers = profile.keymap.layers
        if layers[profile.keymap.baseLayerID] == nil {
            diagnostics.append(ProfileDiagnostic(
                severity: .error,
                path: "baseLayer",
                message: L10n.tr("diag.val.baseLayerMissing", profile.keymap.baseLayerID.rawValue)
            ))
        }

        for (idx, layerID) in profile.keymap.layerOrder.enumerated() where layers[layerID] == nil {
            diagnostics.append(ProfileDiagnostic(
                severity: .error,
                path: "layerOrder[\(idx)]",
                message: L10n.tr("diag.val.cycleLayerMissing", layerID.rawValue)
            ))
        }

        for (idx, rule) in profile.keymap.appRules.enumerated() {
            if rule.bundleIDs.isEmpty {
                diagnostics.append(ProfileDiagnostic(
                    severity: .error,
                    path: "appRules[\(idx)].bundleIDs",
                    message: L10n.tr("diag.val.appRuleNeedsBundleID")
                ))
            }
            if layers[rule.layerID] == nil {
                diagnostics.append(ProfileDiagnostic(
                    severity: .error,
                    path: "appRules[\(idx)].layer",
                    message: L10n.tr("diag.val.appRuleLayerMissing", rule.layerID.rawValue)
                ))
            }
        }

        // 3. Timing & motion & voice timing bounds
        let timing = profile.keymap.timing
        validatePositiveInt(timing.holdMs, path: "timing.holdMs", min: 1, max: 10_000, into: &diagnostics)
        validatePositiveInt(timing.doubleTapWindowMs, path: "timing.doubleTapWindowMs", min: 1, max: 5_000, into: &diagnostics)
        validatePositiveInt(timing.repeatDelayMs, path: "timing.repeatDelayMs", min: 1, max: 5_000, into: &diagnostics)
        validatePositiveInt(timing.repeatIntervalMs, path: "timing.repeatIntervalMs", min: 1, max: 2_000, into: &diagnostics)
        validatePositiveInt(timing.transientTimeoutMs, path: "timing.transientTimeoutMs", min: 1, max: 60_000, into: &diagnostics)
        if timing.prefixHintDelayMs < 0 {
            diagnostics.append(.init(severity: .error, path: "timing.prefixHintDelayMs", message: L10n.tr("diag.val.cannotBeNegative")))
        }
        if timing.overlayIdleTimeoutMs < 0 {
            diagnostics.append(.init(severity: .error, path: "timing.overlayIdleTimeoutMs", message: L10n.tr("diag.val.cannotBeNegativeZeroDisables")))
        }

        validatePointerProfile(profile.motion.pointer, path: "motion.pointer", into: &diagnostics)
        validateScrollProfile(profile.motion.scroll, path: "motion.scroll", into: &diagnostics)

        if profile.voiceTiming.commitGraceMs < 0 {
            diagnostics.append(.init(severity: .error, path: "voice.commitGraceMs", message: L10n.tr("diag.val.cannotBeNegative")))
        }
        if profile.voiceTiming.drainTimeoutMs < 50 {
            diagnostics.append(.init(severity: .error, path: "voice.drainTimeoutMs", message: L10n.tr("diag.val.minMs", 50)))
        }
        if profile.voiceTiming.preRollMaxMs < 200 {
            diagnostics.append(.init(severity: .error, path: "voice.preRollMaxMs", message: L10n.tr("diag.val.minMs", 200)))
        }

        // 4. Per-layer binding & reference checks
        let knownTools: Set<ToolID> = [.gridPointer, .virtualKeyboard, .appSwitcher, .toolPalette]
        for layerID in layers.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let layer = layers[layerID] else { continue }
            let layerPath = "layers.\(layerID.rawValue)"

            if layer.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                diagnostics.append(.init(severity: .error, path: "\(layerPath).name", message: L10n.tr("diag.val.layerNameEmpty")))
            }

            for key in layer.bindings.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
                guard let behavior = layer.bindings[key] else { continue }
                let keyPath = "\(layerPath).bindings.\(key.rawValue)"

                if RC003HardwareSpec.descriptorByKey[key] == nil {
                    diagnostics.append(.init(
                        severity: .warning,
                        path: keyPath,
                        message: L10n.tr("diag.val.nonStandardRC003Key", key.rawValue)
                    ))
                }

                if let holdMs = behavior.timing?.holdMs, holdMs < 1 {
                    diagnostics.append(.init(severity: .error, path: "\(keyPath).holdMs", message: L10n.tr("diag.val.minOneMs")))
                }
                if let dtMs = behavior.timing?.doubleTapWindowMs, dtMs < 1 {
                    diagnostics.append(.init(severity: .error, path: "\(keyPath).doubleTapWindowMs", message: L10n.tr("diag.val.minOneMs")))
                }

                if let tap = behavior.tap {
                    validateAction(tap, path: "\(keyPath).tap", layers: layers, knownTools: knownTools, into: &diagnostics)
                }
                if let doubleTap = behavior.doubleTap {
                    validateAction(doubleTap, path: "\(keyPath).doubleTap", layers: layers, knownTools: knownTools, into: &diagnostics)
                }
                if let hold = behavior.hold {
                    switch hold {
                    case .trigger(let action):
                        validateAction(action, path: "\(keyPath).hold", layers: layers, knownTools: knownTools, into: &diagnostics)
                    case .repeat(let action, _, let delayMs, let intervalMs):
                        validateAction(action, path: "\(keyPath).hold.action", layers: layers, knownTools: knownTools, into: &diagnostics)
                        if let delayMs, delayMs < 1 {
                            diagnostics.append(.init(severity: .error, path: "\(keyPath).hold.delayMs", message: L10n.tr("diag.val.minOneMs")))
                        }
                        if let intervalMs, intervalMs < 1 {
                            diagnostics.append(.init(severity: .error, path: "\(keyPath).hold.intervalMs", message: L10n.tr("diag.val.minOneMs")))
                        }
                    case .continuous(let continuous):
                        switch continuous {
                        case .movePointer(_, let p):
                            validatePointerProfile(p, path: "\(keyPath).hold.profile", into: &diagnostics)
                        case .smoothScroll(_, let s):
                            validateScrollProfile(s, path: "\(keyPath).hold.profile", into: &diagnostics)
                        case .holdChord(let chord), .voicePushToTalk(let chord):
                            if chord.modifiers.isEmpty && chord.key == nil {
                                diagnostics.append(.init(severity: .error, path: "\(keyPath).hold.chord", message: L10n.tr("diag.val.chordEmpty")))
                            }
                        case .peekOverview:
                            break
                        }
                    }
                }
            }
        }

        // 5. Tool fallback keys & tool configs
        for (toolID, keys) in profile.toolFallbackKeys.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            if !knownTools.contains(toolID) {
                diagnostics.append(.init(
                    severity: .warning,
                    path: "toolFallbackKeys.\(toolID.rawValue)",
                    message: L10n.tr("diag.val.unknownTool", toolID.rawValue)
                ))
            }
            for key in keys.sorted(by: { $0.rawValue < $1.rawValue }) where RC003HardwareSpec.descriptorByKey[key] == nil {
                diagnostics.append(.init(
                    severity: .warning,
                    path: "toolFallbackKeys.\(toolID.rawValue)",
                    message: L10n.tr("diag.val.nonStandardFallbackKey", key.rawValue)
                ))
            }
        }

        let grid = profile.gridPointer
        if grid.levels.isEmpty {
            diagnostics.append(.init(severity: .error, path: "tools.gridPointer.levels", message: L10n.tr("diag.val.gridNeedsOneLevel")))
        } else {
            for (idx, level) in grid.levels.enumerated() {
                let lPath = "tools.gridPointer.levels[\(idx)]"
                switch level {
                case .single(let stage):
                    validateGridStage(stage, path: lPath, into: &diagnostics)
                case .combo(let s0, let s1):
                    validateGridStage(s0, path: "\(lPath).stage0", into: &diagnostics)
                    validateGridStage(s1, path: "\(lPath).stage1", into: &diagnostics)
                }
            }
        }
        if grid.actionCycle.isEmpty {
            diagnostics.append(.init(severity: .error, path: "tools.gridPointer.actionCycle", message: L10n.tr("diag.val.actionCycleEmpty")))
        }
        if grid.directClickHoldCancelMs < 1 {
            diagnostics.append(.init(severity: .error, path: "tools.gridPointer.directClickHoldCancelMs", message: L10n.tr("diag.val.minOneMs")))
        }
        if !grid.previewGroups.isEmpty {
            let groupSum = grid.previewGroups.reduce(0, +)
            if groupSum != grid.levels.count {
                diagnostics.append(.init(
                    severity: .warning,
                    path: "tools.gridPointer.previewGroups",
                    message: L10n.tr("diag.val.previewGroupsMismatch", groupSum, grid.levels.count)
                ))
            }
        }

        let vk = profile.virtualKeyboard
        if vk.pages.isEmpty {
            diagnostics.append(.init(severity: .error, path: "tools.virtualKeyboard.pages", message: L10n.tr("diag.val.vkNeedsOnePage")))
        } else {
            var seenPageIDs = Set<String>()
            for (pIdx, page) in vk.pages.enumerated() {
                let pPath = "tools.virtualKeyboard.pages.\(page.id.isEmpty ? String(pIdx) : page.id)"
                if page.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    diagnostics.append(.init(severity: .error, path: "\(pPath).id", message: L10n.tr("diag.val.pageIDEmpty")))
                } else if !seenPageIDs.insert(page.id).inserted {
                    diagnostics.append(.init(severity: .error, path: "\(pPath).id", message: L10n.tr("diag.val.pageIDDuplicate", page.id)))
                }
                if page.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    diagnostics.append(.init(severity: .error, path: "\(pPath).name", message: L10n.tr("diag.val.pageNameEmpty")))
                }
                if page.rows < 1 || page.cols < 1 {
                    diagnostics.append(.init(severity: .error, path: pPath, message: L10n.tr("diag.val.pageDimsPositive")))
                }
                let expectedCount = page.rows * page.cols
                if page.cells.count != expectedCount {
                    diagnostics.append(.init(
                        severity: .error,
                        path: "\(pPath).cells",
                        message: L10n.tr("diag.val.cellCountMismatch", page.cells.count, page.rows, page.cols, expectedCount)
                    ))
                }
                if !page.cells.contains(where: { !$0.isEmpty }) {
                    diagnostics.append(.init(severity: .error, path: "\(pPath).cells", message: L10n.tr("diag.val.pageNeedsNavigableCell")))
                }
                for (cIdx, cell) in page.cells.enumerated() {
                    if case .action(let action, _) = cell.kind {
                        let r = cIdx / max(1, page.cols)
                        let c = cIdx % max(1, page.cols)
                        validateAction(
                            action,
                            path: "\(pPath).cells.r\(r)c\(c).action",
                            layers: layers,
                            knownTools: knownTools,
                            into: &diagnostics
                        )
                    }
                }
            }

            let firstPage = vk.pages[0]
            if vk.initialRow < 0 || vk.initialRow >= firstPage.rows {
                diagnostics.append(.init(
                    severity: .error,
                    path: "tools.virtualKeyboard.initialRow",
                    message: L10n.tr("diag.val.initialRowOutOfRange", vk.initialRow, firstPage.rows)
                ))
            }
            if vk.initialCol < 0 || vk.initialCol >= firstPage.cols {
                diagnostics.append(.init(
                    severity: .error,
                    path: "tools.virtualKeyboard.initialCol",
                    message: L10n.tr("diag.val.initialColOutOfRange", vk.initialCol, firstPage.cols)
                ))
            }
        }

        let tp = profile.toolPalette
        if tp.pages.isEmpty {
            diagnostics.append(.init(severity: .error, path: "tools.toolPalette.pages", message: L10n.tr("diag.val.paletteNeedsOnePage")))
        } else {
            var seenPageIDs = Set<String>()
            for (pIdx, page) in tp.pages.enumerated() {
                let pPath = "tools.toolPalette.pages.\(page.id.isEmpty ? String(pIdx) : page.id)"
                if page.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    diagnostics.append(.init(severity: .error, path: "\(pPath).id", message: L10n.tr("diag.val.pageIDEmpty")))
                } else if !seenPageIDs.insert(page.id).inserted {
                    diagnostics.append(.init(severity: .error, path: "\(pPath).id", message: L10n.tr("diag.val.pageIDDuplicate", page.id)))
                }
                if page.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    diagnostics.append(.init(severity: .error, path: "\(pPath).name", message: L10n.tr("diag.val.pageNameEmpty")))
                }
                if page.columns < 1 || page.columns > 5 {
                    diagnostics.append(.init(severity: .error, path: "\(pPath).columns", message: L10n.tr("diag.val.paletteColsRange")))
                }
                if page.items.isEmpty {
                    diagnostics.append(.init(severity: .error, path: "\(pPath).items", message: L10n.tr("diag.val.palettePageNeedsItem")))
                }
                for (iIdx, item) in page.items.enumerated() {
                    let iPath = "\(pPath).items[\(iIdx)]"
                    if item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        diagnostics.append(.init(severity: .error, path: "\(iPath).title", message: L10n.tr("diag.val.paletteItemTitleEmpty")))
                    }
                    validateAction(
                        item.action,
                        path: "\(iPath).action",
                        layers: layers,
                        knownTools: knownTools,
                        into: &diagnostics
                    )
                }
            }
        }
        if tp.repeatDelayMs < 1 {
            diagnostics.append(.init(severity: .error, path: "tools.toolPalette.repeatDelayMs", message: L10n.tr("diag.val.minOneMs")))
        }
        if tp.repeatIntervalMs < 1 {
            diagnostics.append(.init(severity: .error, path: "tools.toolPalette.repeatIntervalMs", message: L10n.tr("diag.val.minOneMs")))
        }

        let sw = profile.appSwitcher
        if sw.repeatDelayMs < 1 {
            diagnostics.append(.init(severity: .error, path: "tools.appSwitcher.repeatDelayMs", message: L10n.tr("diag.val.minOneMs")))
        }
        if sw.repeatIntervalMs < 1 {
            diagnostics.append(.init(severity: .error, path: "tools.appSwitcher.repeatIntervalMs", message: L10n.tr("diag.val.minOneMs")))
        }

        // 6. Reachability & security warnings
        let cycleIDs = profile.keymap.cycleLayerIDs
        let anyCycleHasOverview = cycleIDs.contains { id in
            guard let layer = layers[id] else { return false }
            return layerHasAction(layer) { action in
                if case .engine(.toggleOverview) = action { return true }
                return false
            }
        }
        if !cycleIDs.isEmpty && !anyCycleHasOverview {
            diagnostics.append(.init(
                severity: .warning,
                path: "layers",
                message: L10n.tr("diag.val.noOverviewBinding")
            ))
        }

        if cycleIDs.count > 1 {
            for id in cycleIDs {
                guard let layer = layers[id] else { continue }
                let canExit = layerHasAction(layer) { action in
                    switch action {
                    case .engine(.cycleLayer), .engine(.setLayer), .engine(.toggleLayer),
                         .engine(.resetLayer), .engine(.toggleOverview), .engine(.resetAll):
                        return true
                    default:
                        return false
                    }
                }
                if !canExit {
                    diagnostics.append(.init(
                        severity: .warning,
                        path: "layers.\(id.rawValue)",
                        message: L10n.tr("diag.val.layerNoExit", layer.displayName)
                    ))
                }
            }
        }

        let commands = profile.externalCommands()
        if !commands.isEmpty && !allowExternalCommands {
            diagnostics.append(.init(
                severity: .warning,
                path: "layers",
                message: L10n.tr("diag.val.externalCommandsBlocked", commands.count)
            ))
        }

        return diagnostics
    }

    private static func validateAction(
        _ action: Action,
        path: String,
        layers: [LayerID: Layer],
        knownTools: Set<ToolID>,
        into diagnostics: inout [ProfileDiagnostic]
    ) {
        switch action {
        case .engine(let eng):
            switch eng {
            case .setLayer(let id), .toggleLayer(let id):
                if layers[id] == nil {
                    diagnostics.append(.init(severity: .error, path: path, message: L10n.tr("diag.val.targetLayerMissing", id.rawValue)))
                }
            case .pushTransient(let id, let timeoutMs):
                if layers[id] == nil {
                    diagnostics.append(.init(severity: .error, path: path, message: L10n.tr("diag.val.transientLayerMissing", id.rawValue)))
                }
                if let timeoutMs, timeoutMs < 1 {
                    diagnostics.append(.init(severity: .error, path: "\(path).timeoutMs", message: L10n.tr("diag.val.timeoutMinOneMs")))
                }
            case .openTool(let toolID):
                if !knownTools.contains(toolID) {
                    diagnostics.append(.init(severity: .error, path: path, message: L10n.tr("diag.val.unknownBuiltinTool", toolID.rawValue)))
                }
            case .cycleLayer(let step):
                if step == 0 {
                    diagnostics.append(.init(severity: .error, path: path, message: L10n.tr("diag.val.cycleStepZero")))
                }
            case .resetLayer, .popTransient, .toggleOverview, .resetAll:
                break
            }

        case .input(let inp):
            switch inp {
            case .keyChord(let chord):
                if chord.modifiers.isEmpty && chord.key == nil {
                    diagnostics.append(.init(severity: .error, path: path, message: L10n.tr("diag.val.chordEmpty")))
                }
            case .scrollStep(_, let pixels):
                if pixels <= 0 {
                    diagnostics.append(.init(severity: .error, path: "\(path).pixels", message: L10n.tr("diag.val.scrollPixelsPositive")))
                }
            case .mouseClick, .mediaKey:
                break
            }

        case .os(let os):
            switch os {
            case .voiceToggle(let chord, let tapCount):
                if chord.modifiers.isEmpty && chord.key == nil {
                    diagnostics.append(.init(severity: .error, path: path, message: L10n.tr("diag.val.voiceChordEmpty")))
                }
                if tapCount < 1 || tapCount > 3 {
                    diagnostics.append(.init(severity: .error, path: "\(path).tapCount", message: L10n.tr("diag.val.voiceTapCountRange")))
                }
            case .activateApp(let bundleID):
                if bundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    diagnostics.append(.init(severity: .error, path: path, message: L10n.tr("diag.val.bundleIDEmpty")))
                }
            case .runCommand(let spec):
                if spec.executable.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    diagnostics.append(.init(severity: .error, path: "\(path).executable", message: L10n.tr("diag.val.executableEmpty")))
                }
            default:
                break
            }

        case .macro(let macro):
            if macro.steps.isEmpty {
                diagnostics.append(.init(severity: .error, path: "\(path).steps", message: L10n.tr("diag.val.macroNeedsOneStep")))
            }
            for (idx, step) in macro.steps.enumerated() {
                switch step {
                case .input(let inp):
                    validateAction(.input(inp), path: "\(path).steps[\(idx)]", layers: layers, knownTools: knownTools, into: &diagnostics)
                case .os(let os):
                    validateAction(.os(os), path: "\(path).steps[\(idx)]", layers: layers, knownTools: knownTools, into: &diagnostics)
                case .delay(let ms):
                    if ms < 0 {
                        diagnostics.append(.init(severity: .error, path: "\(path).steps[\(idx)].delayMs", message: L10n.tr("diag.val.delayNegative")))
                    }
                }
            }
        }
    }

    private static func validatePositiveInt(
        _ value: Int,
        path: String,
        min: Int,
        max: Int,
        into diagnostics: inout [ProfileDiagnostic]
    ) {
        if value < min {
            diagnostics.append(.init(severity: .error, path: path, message: L10n.tr("diag.val.minInt", min)))
        } else if value > max {
            diagnostics.append(.init(severity: .warning, path: path, message: L10n.tr("diag.val.largeIntWarning", value, max)))
        }
    }

    private static func validateGridStage(
        _ stage: GridStageSpec,
        path: String,
        into diagnostics: inout [ProfileDiagnostic]
    ) {
        if stage.rows < 1 {
            diagnostics.append(.init(severity: .error, path: "\(path).rows", message: L10n.tr("diag.val.minInt", 1)))
        }
        if stage.cols < 1 {
            diagnostics.append(.init(severity: .error, path: "\(path).cols", message: L10n.tr("diag.val.minInt", 1)))
        }
        let expected = max(1, stage.rows) * max(1, stage.cols)
        if stage.keys.count != expected {
            diagnostics.append(.init(
                severity: .error,
                path: "\(path).keys",
                message: L10n.tr("diag.val.gridKeysMismatch", stage.keys.count, stage.rows, stage.cols, expected)
            ))
        }
        if stage.labels.count != expected {
            diagnostics.append(.init(
                severity: .error,
                path: "\(path).labels",
                message: L10n.tr("diag.val.gridLabelsMismatch", stage.labels.count, stage.rows, stage.cols, expected)
            ))
        }
        var seenKeys = Set<KeyID>()
        for key in stage.keys {
            if !seenKeys.insert(key).inserted {
                diagnostics.append(.init(severity: .error, path: "\(path).keys", message: L10n.tr("diag.val.gridDuplicateKey", key.rawValue)))
            }
            if RC003HardwareSpec.descriptorByKey[key] == nil {
                diagnostics.append(.init(severity: .warning, path: "\(path).keys", message: L10n.tr("diag.val.gridNonStandardKey", key.rawValue)))
            }
        }
    }

    private static func validatePointerProfile(
        _ profile: PointerSpeedProfile,
        path: String,
        into diagnostics: inout [ProfileDiagnostic]
    ) {
        if profile.initialNudgePt < 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).initialNudgePt", message: L10n.tr("diag.val.cannotBeNegative")))
        }
        if profile.startSpeedPtPerSec <= 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).startSpeedPtPerSec", message: L10n.tr("diag.val.mustBePositive")))
        }
        if profile.maxSpeedPtPerSec < profile.startSpeedPtPerSec {
            diagnostics.append(.init(severity: .error, path: "\(path).maxSpeedPtPerSec", message: L10n.tr("diag.val.maxBelowStart")))
        }
        if profile.rampDurationSec <= 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).rampDurationSec", message: L10n.tr("diag.val.rampPositive")))
        }
        if profile.accelerationExponent <= 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).accelerationExponent", message: L10n.tr("diag.val.exponentPositive")))
        }
    }

    private static func validateScrollProfile(
        _ profile: ScrollSpeedProfile,
        path: String,
        into diagnostics: inout [ProfileDiagnostic]
    ) {
        if profile.initialNudgePx < 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).initialNudgePx", message: L10n.tr("diag.val.cannotBeNegative")))
        }
        if profile.startSpeedPxPerSec <= 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).startSpeedPxPerSec", message: L10n.tr("diag.val.mustBePositive")))
        }
        if profile.maxSpeedPxPerSec < profile.startSpeedPxPerSec {
            diagnostics.append(.init(severity: .error, path: "\(path).maxSpeedPxPerSec", message: L10n.tr("diag.val.maxBelowStart")))
        }
        if profile.rampDurationSec <= 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).rampDurationSec", message: L10n.tr("diag.val.rampPositive")))
        }
        if profile.accelerationExponent <= 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).accelerationExponent", message: L10n.tr("diag.val.exponentPositive")))
        }
    }

    private static func layerHasAction(_ layer: Layer, matching predicate: (Action) -> Bool) -> Bool {
        for behavior in layer.bindings.values {
            if let tap = behavior.tap, predicate(tap) { return true }
            if let dt = behavior.doubleTap, predicate(dt) { return true }
            switch behavior.hold {
            case .trigger(let action), .repeat(let action, _, _, _):
                if predicate(action) { return true }
            case .continuous, nil:
                break
            }
        }
        return false
    }
}
