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
                message: "不支持的配置版本 \(profile.schemaVersion)（当前仅支持版本 \(KeymoteProfile.currentSchemaVersion)）"
            ))
        }

        // 2. Base layer & layer references
        let layers = profile.keymap.layers
        if layers[profile.keymap.baseLayerID] == nil {
            diagnostics.append(ProfileDiagnostic(
                severity: .error,
                path: "baseLayer",
                message: "默认底座层 \"\(profile.keymap.baseLayerID.rawValue)\" 不存在"
            ))
        }

        for (idx, layerID) in profile.keymap.layerOrder.enumerated() where layers[layerID] == nil {
            diagnostics.append(ProfileDiagnostic(
                severity: .error,
                path: "layerOrder[\(idx)]",
                message: "主循环层 \"\(layerID.rawValue)\" 不存在"
            ))
        }

        for (idx, rule) in profile.keymap.appRules.enumerated() {
            if rule.bundleIDs.isEmpty {
                diagnostics.append(ProfileDiagnostic(
                    severity: .error,
                    path: "appRules[\(idx)].bundleIDs",
                    message: "应用规则必须至少包含一个 bundleID"
                ))
            }
            if layers[rule.layerID] == nil {
                diagnostics.append(ProfileDiagnostic(
                    severity: .error,
                    path: "appRules[\(idx)].layer",
                    message: "应用规则引用的层 \"\(rule.layerID.rawValue)\" 不存在"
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
            diagnostics.append(.init(severity: .error, path: "timing.prefixHintDelayMs", message: "不能为负数"))
        }
        if timing.overlayIdleTimeoutMs < 0 {
            diagnostics.append(.init(severity: .error, path: "timing.overlayIdleTimeoutMs", message: "不能为负数（设为 0 可关闭自动退出）"))
        }

        validatePointerProfile(profile.motion.pointer, path: "motion.pointer", into: &diagnostics)
        validateScrollProfile(profile.motion.scroll, path: "motion.scroll", into: &diagnostics)

        if profile.voiceTiming.commitGraceMs < 0 {
            diagnostics.append(.init(severity: .error, path: "voice.commitGraceMs", message: "不能为负数"))
        }
        if profile.voiceTiming.drainTimeoutMs < 50 {
            diagnostics.append(.init(severity: .error, path: "voice.drainTimeoutMs", message: "不能小于 50 ms"))
        }
        if profile.voiceTiming.preRollMaxMs < 200 {
            diagnostics.append(.init(severity: .error, path: "voice.preRollMaxMs", message: "不能小于 200 ms"))
        }

        // 4. Per-layer binding & reference checks
        let knownTools: Set<ToolID> = [.gridPointer, .virtualKeyboard, .appSwitcher]
        for layerID in layers.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let layer = layers[layerID] else { continue }
            let layerPath = "layers.\(layerID.rawValue)"

            if layer.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                diagnostics.append(.init(severity: .error, path: "\(layerPath).name", message: "层显示名不能为空"))
            }

            for key in layer.bindings.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
                guard let behavior = layer.bindings[key] else { continue }
                let keyPath = "\(layerPath).bindings.\(key.rawValue)"

                if RC003HardwareSpec.descriptorByKey[key] == nil {
                    diagnostics.append(.init(
                        severity: .warning,
                        path: keyPath,
                        message: "按键 \"\(key.rawValue)\" 非标准 RC003 13 键（在 RC003 硬件上不会被触发）"
                    ))
                }

                if let holdMs = behavior.timing?.holdMs, holdMs < 1 {
                    diagnostics.append(.init(severity: .error, path: "\(keyPath).holdMs", message: "必须大于等于 1 ms"))
                }
                if let dtMs = behavior.timing?.doubleTapWindowMs, dtMs < 1 {
                    diagnostics.append(.init(severity: .error, path: "\(keyPath).doubleTapWindowMs", message: "必须大于等于 1 ms"))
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
                            diagnostics.append(.init(severity: .error, path: "\(keyPath).hold.delayMs", message: "必须大于等于 1 ms"))
                        }
                        if let intervalMs, intervalMs < 1 {
                            diagnostics.append(.init(severity: .error, path: "\(keyPath).hold.intervalMs", message: "必须大于等于 1 ms"))
                        }
                    case .continuous(let continuous):
                        switch continuous {
                        case .movePointer(_, let p):
                            validatePointerProfile(p, path: "\(keyPath).hold.profile", into: &diagnostics)
                        case .smoothScroll(_, let s):
                            validateScrollProfile(s, path: "\(keyPath).hold.profile", into: &diagnostics)
                        case .holdChord(let chord), .voicePushToTalk(let chord):
                            if chord.modifiers.isEmpty && chord.key == nil {
                                diagnostics.append(.init(severity: .error, path: "\(keyPath).hold.chord", message: "快捷键不能为空"))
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
                    message: "未知工具 \"\(toolID.rawValue)\""
                ))
            }
            for key in keys.sorted(by: { $0.rawValue < $1.rawValue }) where RC003HardwareSpec.descriptorByKey[key] == nil {
                diagnostics.append(.init(
                    severity: .warning,
                    path: "toolFallbackKeys.\(toolID.rawValue)",
                    message: "回退键 \"\(key.rawValue)\" 非标准 RC003 13 键"
                ))
            }
        }

        let grid = profile.gridPointer
        if grid.levels.isEmpty {
            diagnostics.append(.init(severity: .error, path: "tools.gridPointer.levels", message: "网格指针至少需要 1 个分级"))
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
            diagnostics.append(.init(severity: .error, path: "tools.gridPointer.actionCycle", message: "点击动作循环列表不能为空"))
        }
        if grid.directClickHoldCancelMs < 1 {
            diagnostics.append(.init(severity: .error, path: "tools.gridPointer.directClickHoldCancelMs", message: "必须大于等于 1 ms"))
        }
        if !grid.previewGroups.isEmpty {
            let groupSum = grid.previewGroups.reduce(0, +)
            if groupSum != grid.levels.count {
                diagnostics.append(.init(
                    severity: .warning,
                    path: "tools.gridPointer.previewGroups",
                    message: "分组总和（\(groupSum)）与当前网格总级数（\(grid.levels.count)）不一致"
                ))
            }
        }

        let vk = profile.virtualKeyboard
        if vk.pages.isEmpty {
            diagnostics.append(.init(severity: .error, path: "tools.virtualKeyboard.pages", message: "虚拟键盘至少需要 1 页"))
        } else {
            var seenPageIDs = Set<String>()
            for (pIdx, page) in vk.pages.enumerated() {
                let pPath = "tools.virtualKeyboard.pages.\(page.id.isEmpty ? String(pIdx) : page.id)"
                if page.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    diagnostics.append(.init(severity: .error, path: "\(pPath).id", message: "页面 id 不能为空"))
                } else if !seenPageIDs.insert(page.id).inserted {
                    diagnostics.append(.init(severity: .error, path: "\(pPath).id", message: "页面 id \"\(page.id)\" 重复"))
                }
                if page.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    diagnostics.append(.init(severity: .error, path: "\(pPath).name", message: "页面名称不能为空"))
                }
                if page.rows < 1 || page.cols < 1 {
                    diagnostics.append(.init(severity: .error, path: pPath, message: "页面行列数必须为正整数"))
                }
                let expectedCount = page.rows * page.cols
                if page.cells.count != expectedCount {
                    diagnostics.append(.init(
                        severity: .error,
                        path: "\(pPath).cells",
                        message: "单元格总数（\(page.cells.count)）与 \(page.rows)×\(page.cols)（\(expectedCount)）不匹配"
                    ))
                }
                if !page.cells.contains(where: { !$0.isEmpty }) {
                    diagnostics.append(.init(severity: .error, path: "\(pPath).cells", message: "页面至少需要包含 1 个非空白单元格"))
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
                    message: "初始行 \(vk.initialRow) 超出范围（0..<\(firstPage.rows)）"
                ))
            }
            if vk.initialCol < 0 || vk.initialCol >= firstPage.cols {
                diagnostics.append(.init(
                    severity: .error,
                    path: "tools.virtualKeyboard.initialCol",
                    message: "初始列 \(vk.initialCol) 超出范围（0..<\(firstPage.cols)）"
                ))
            }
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
                message: "当前主循环层均未绑定 toggleOverview，将无法通过遥控器呼出全屏总览"
            ))
        }

        if cycleIDs.count > 1 {
            for id in cycleIDs {
                guard let layer = layers[id] else { continue }
                let canExit = layerHasAction(layer) { action in
                    switch action {
                    case .engine(.cycleLayer), .engine(.setLayer), .engine(.toggleLayer),
                         .engine(.clearLockedLayer), .engine(.toggleOverview), .engine(.resetAll):
                        return true
                    default:
                        return false
                    }
                }
                if !canExit {
                    diagnostics.append(.init(
                        severity: .warning,
                        path: "layers.\(id.rawValue)",
                        message: "主循环层 \"\(layer.name)\" 未绑定任何切层/总览/复位动作，切入后只能从菜单栏切出"
                    ))
                }
            }
        }

        let commands = profile.externalCommands()
        if !commands.isEmpty && !allowExternalCommands {
            diagnostics.append(.init(
                severity: .warning,
                path: "layers",
                message: "配置包含 \(commands.count) 个外部命令动作（当前处于安全拦截状态，可在菜单栏启用）"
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
                    diagnostics.append(.init(severity: .error, path: path, message: "引用的目标层 \"\(id.rawValue)\" 不存在"))
                }
            case .pushTransient(let id, let timeoutMs):
                if layers[id] == nil {
                    diagnostics.append(.init(severity: .error, path: path, message: "引用的临时前缀层 \"\(id.rawValue)\" 不存在"))
                }
                if let timeoutMs, timeoutMs < 1 {
                    diagnostics.append(.init(severity: .error, path: "\(path).timeoutMs", message: "超时时间必须大于等于 1 ms"))
                }
            case .openTool(let toolID):
                if !knownTools.contains(toolID) {
                    diagnostics.append(.init(severity: .error, path: path, message: "未知内置工具 \"\(toolID.rawValue)\""))
                }
            case .cycleLayer(let step):
                if step == 0 {
                    diagnostics.append(.init(severity: .error, path: path, message: "cycleLayer 的 step 不能为 0"))
                }
            case .clearLockedLayer, .popTransient, .toggleOverview, .resetAll:
                break
            }

        case .input(let inp):
            switch inp {
            case .keyChord(let chord):
                if chord.modifiers.isEmpty && chord.key == nil {
                    diagnostics.append(.init(severity: .error, path: path, message: "快捷键不能为空"))
                }
            case .scrollStep(_, let pixels):
                if pixels <= 0 {
                    diagnostics.append(.init(severity: .error, path: "\(path).pixels", message: "离散滚轮步长必须大于 0"))
                }
            case .mouseClick, .mediaKey:
                break
            }

        case .os(let os):
            switch os {
            case .voiceToggle(let chord, let tapCount):
                if chord.modifiers.isEmpty && chord.key == nil {
                    diagnostics.append(.init(severity: .error, path: path, message: "语音开关快捷键不能为空"))
                }
                if tapCount < 1 || tapCount > 3 {
                    diagnostics.append(.init(severity: .error, path: "\(path).tapCount", message: "语音开关连按次数必须在 1 到 3 之间"))
                }
            case .activateApp(let bundleID):
                if bundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    diagnostics.append(.init(severity: .error, path: path, message: "bundleID 不能为空"))
                }
            case .runCommand(let spec):
                if spec.executable.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    diagnostics.append(.init(severity: .error, path: "\(path).executable", message: "可执行文件路径不能为空"))
                }
            default:
                break
            }

        case .macro(let macro):
            if macro.steps.isEmpty {
                diagnostics.append(.init(severity: .error, path: "\(path).steps", message: "宏动作至少需要 1 个步骤"))
            }
            for (idx, step) in macro.steps.enumerated() {
                switch step {
                case .input(let inp):
                    validateAction(.input(inp), path: "\(path).steps[\(idx)]", layers: layers, knownTools: knownTools, into: &diagnostics)
                case .os(let os):
                    validateAction(.os(os), path: "\(path).steps[\(idx)]", layers: layers, knownTools: knownTools, into: &diagnostics)
                case .delay(let ms):
                    if ms < 0 {
                        diagnostics.append(.init(severity: .error, path: "\(path).steps[\(idx)].delayMs", message: "延时不能为负数"))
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
            diagnostics.append(.init(severity: .error, path: path, message: "必须大于等于 \(min)"))
        } else if value > max {
            diagnostics.append(.init(severity: .warning, path: path, message: "数值 \(value) 偏大（建议 ≤ \(max)）"))
        }
    }

    private static func validateGridStage(
        _ stage: GridStageSpec,
        path: String,
        into diagnostics: inout [ProfileDiagnostic]
    ) {
        if stage.rows < 1 {
            diagnostics.append(.init(severity: .error, path: "\(path).rows", message: "必须大于等于 1"))
        }
        if stage.cols < 1 {
            diagnostics.append(.init(severity: .error, path: "\(path).cols", message: "必须大于等于 1"))
        }
        let expected = max(1, stage.rows) * max(1, stage.cols)
        if stage.keys.count != expected {
            diagnostics.append(.init(
                severity: .error,
                path: "\(path).keys",
                message: "按键数（\(stage.keys.count)）与 \(stage.rows)×\(stage.cols)（\(expected)）不匹配"
            ))
        }
        if stage.labels.count != expected {
            diagnostics.append(.init(
                severity: .error,
                path: "\(path).labels",
                message: "标签数（\(stage.labels.count)）与 \(stage.rows)×\(stage.cols)（\(expected)）不匹配"
            ))
        }
        var seenKeys = Set<KeyID>()
        for key in stage.keys {
            if !seenKeys.insert(key).inserted {
                diagnostics.append(.init(severity: .error, path: "\(path).keys", message: "同一阶段内存在重复按键 \"\(key.rawValue)\""))
            }
            if RC003HardwareSpec.descriptorByKey[key] == nil {
                diagnostics.append(.init(severity: .warning, path: "\(path).keys", message: "按键 \"\(key.rawValue)\" 非标准 RC003 13 键"))
            }
        }
    }

    private static func validatePointerProfile(
        _ profile: PointerSpeedProfile,
        path: String,
        into diagnostics: inout [ProfileDiagnostic]
    ) {
        if profile.initialNudgePt < 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).initialNudgePt", message: "不能为负数"))
        }
        if profile.startSpeedPtPerSec <= 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).startSpeedPtPerSec", message: "必须大于 0"))
        }
        if profile.maxSpeedPtPerSec < profile.startSpeedPtPerSec {
            diagnostics.append(.init(severity: .error, path: "\(path).maxSpeedPtPerSec", message: "最大速度不能小于起始速度"))
        }
        if profile.rampDurationSec <= 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).rampDurationSec", message: "加速时间必须大于 0"))
        }
        if profile.accelerationExponent <= 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).accelerationExponent", message: "加速指数必须大于 0"))
        }
    }

    private static func validateScrollProfile(
        _ profile: ScrollSpeedProfile,
        path: String,
        into diagnostics: inout [ProfileDiagnostic]
    ) {
        if profile.initialNudgePx < 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).initialNudgePx", message: "不能为负数"))
        }
        if profile.startSpeedPxPerSec <= 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).startSpeedPxPerSec", message: "必须大于 0"))
        }
        if profile.maxSpeedPxPerSec < profile.startSpeedPxPerSec {
            diagnostics.append(.init(severity: .error, path: "\(path).maxSpeedPxPerSec", message: "最大速度不能小于起始速度"))
        }
        if profile.rampDurationSec <= 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).rampDurationSec", message: "加速时间必须大于 0"))
        }
        if profile.accelerationExponent <= 0 {
            diagnostics.append(.init(severity: .error, path: "\(path).accelerationExponent", message: "加速指数必须大于 0"))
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
