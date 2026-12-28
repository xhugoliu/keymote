import Foundation

/// Decodes human-friendly JSONC external profiles, merges them onto built-in presets + shared templates,
/// validates semantics, and exports effective `KeymoteProfile` instances in the same flat JSON DSL.
public enum ProfileCodec {
    public static let schemaFilename = "keymote.schema.json"
    public static let defaultConfigFilename = "config.jsonc"

    /// Minimal incremental starter template created the first time a user clicks "打开配置".
    public static let starterTemplateJSONC: String = """
    {
      "$schema": "./\(schemaFilename)",
      "schemaVersion": \(KeymoteProfile.currentSchemaVersion),
      // 默认继承内置预设（默认 / 影音 2 层 + 网格指针 + 虚拟键盘），仅需填写差异项；
      // 如需从零完全自定义，改为 "none"。
      "extends": "builtin:default",

      // 示例 1：微调全局鼠标光标或滚轮速度（取消注释即可生效）
      // "motion": {
      //   "pointer": { "maxSpeedPtPerSec": 1400 },
      //   "scroll": { "invertDirection": false }
      // },

      // 示例 2：仅覆盖默认层的个别按键（例如更换第三方语音输入法快捷键）
      // "layers": {
      //   "base": {
      //     "bindings": {
      //       "voice": {
      //         "tap": "voiceToggle:lopt+space",
      //         "doubleTap": "os:cycleVoiceMicSource",
      //         "hold": "voicePTT:ropt+space",
      //         "holdMs": 220,
      //         "doubleTapWindowMs": 200,
      //         "label": "语音"
      //       }
      //     }
      //   }
      // }
    }
    """

    // MARK: - Load & Resolve Pipeline

    public static func load(
        jsonc: String,
        allowExternalCommands: Bool = true
    ) -> ProfileResolutionResult {
        let stripped = JSONCPreprocessor.strip(jsonc)
        if let stripError = stripped.error {
            return ProfileResolutionResult(profile: nil, diagnostics: [stripError])
        }

        let rawRoot: Any
        do {
            rawRoot = try JSONSerialization.jsonObject(with: stripped.jsonData, options: [])
        } catch {
            return ProfileResolutionResult(
                profile: nil,
                diagnostics: [JSONCPreprocessor.extractSyntaxDiagnostic(from: error, source: jsonc)]
            )
        }

        guard let root = rawRoot as? [String: Any] else {
            return ProfileResolutionResult(
                profile: nil,
                diagnostics: [ProfileDiagnostic(severity: .error, path: "", message: "配置文件顶层必须是 JSON 对象 { ... }")]
            )
        }

        var ctx = ParseContext()
        let merged = parseAndMergeRoot(root, ctx: &ctx)

        if ctx.hasErrors {
            return ProfileResolutionResult(profile: nil, diagnostics: ctx.diagnostics)
        }

        let validationDiagnostics = ProfileValidator.validate(
            profile: merged,
            allowExternalCommands: allowExternalCommands
        )
        let allDiagnostics = ctx.diagnostics + validationDiagnostics
        let hasAnyError = allDiagnostics.contains { $0.severity == .error }
        return ProfileResolutionResult(
            profile: hasAnyError ? nil : merged,
            diagnostics: allDiagnostics
        )
    }

    // MARK: - Export Effective Profile as Flat JSON DSL

    public static func exportJSON(profile: KeymoteProfile) throws -> String {
        var root: [String: Any] = [
            "$schema": "./\(schemaFilename)",
            "schemaVersion": profile.schemaVersion,
            "extends": "none",
            "baseLayer": profile.keymap.baseLayerID.rawValue,
            "layerOrder": profile.keymap.layerOrder.map(\.rawValue),
            "timing": [
                "holdMs": profile.keymap.timing.holdMs,
                "doubleTapWindowMs": profile.keymap.timing.doubleTapWindowMs,
                "repeatDelayMs": profile.keymap.timing.repeatDelayMs,
                "repeatIntervalMs": profile.keymap.timing.repeatIntervalMs,
                "transientTimeoutMs": profile.keymap.timing.transientTimeoutMs,
                "prefixHintDelayMs": profile.keymap.timing.prefixHintDelayMs,
                "overlayIdleTimeoutMs": profile.keymap.timing.overlayIdleTimeoutMs,
            ],
            "motion": [
                "pointer": encodePointerProfile(profile.motion.pointer),
                "scroll": encodeScrollProfile(profile.motion.scroll),
            ],
            "voice": [
                "fallbackToSystemWhenUnavailable": profile.voiceTiming.fallbackToSystemWhenUnavailable,
                "commitGraceMs": profile.voiceTiming.commitGraceMs,
                "drainTimeoutMs": profile.voiceTiming.drainTimeoutMs,
                "preRollMaxMs": profile.voiceTiming.preRollMaxMs,
            ],
        ]

        var layersDict: [String: Any] = [:]
        for layerID in profile.keymap.allOrderedLayerIDs {
            guard let layer = profile.keymap.layers[layerID] else { continue }
            var layerObj: [String: Any] = ["name": layer.name]
            if let accent = layer.accentHex {
                layerObj["accentHex"] = accent
            }
            var bindingsDict: [String: Any] = [:]
            for key in layer.bindings.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
                guard let behavior = layer.bindings[key], !behavior.isEmpty else { continue }
                bindingsDict[key.rawValue] = encodeKeyBehavior(behavior, defaultMotion: profile.motion)
            }
            layerObj["bindings"] = bindingsDict
            layersDict[layerID.rawValue] = layerObj
        }
        root["layers"] = layersDict

        if !profile.keymap.appRules.isEmpty {
            root["appRules"] = profile.keymap.appRules.map { rule -> [String: Any] in
                [
                    "bundleIDs": rule.bundleIDs,
                    "layer": rule.layerID.rawValue,
                ]
            }
        }

        var fallbackDict: [String: Any] = [:]
        for (toolID, keys) in profile.toolFallbackKeys {
            fallbackDict[toolID.rawValue] = keys.map(\.rawValue).sorted()
        }
        root["toolFallbackKeys"] = fallbackDict

        root["tools"] = [
            "gridPointer": encodeGridPointerConfig(profile.gridPointer),
            "virtualKeyboard": encodeVirtualKeyboardConfig(profile.virtualKeyboard),
        ]

        let data = try JSONSerialization.data(
            withJSONObject: root,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        return String(decoding: data, as: UTF8.self) + "\n"
    }

    // MARK: - Internal Parsing & Merging

    private struct ParseContext {
        var diagnostics: [ProfileDiagnostic] = []

        var hasErrors: Bool {
            diagnostics.contains { $0.severity == .error }
        }

        mutating func error(_ path: String, _ message: String) {
            diagnostics.append(ProfileDiagnostic(severity: .error, path: path, message: message))
        }

        mutating func warning(_ path: String, _ message: String) {
            diagnostics.append(ProfileDiagnostic(severity: .warning, path: path, message: message))
        }
    }

    private enum BindingPatch {
        case remove
        case set(KeyBehavior, inheritsGlobalMotion: Bool)
    }

    private static let allowedRootKeys: Set<String> = [
        "$schema", "schemaVersion", "extends", "baseLayer", "layerOrder",
        "timing", "motion", "templates", "layers", "appRulesMode", "appRules",
        "toolFallbackKeys", "voice", "tools",
    ]

    private static func parseAndMergeRoot(_ root: [String: Any], ctx: inout ParseContext) -> KeymoteProfile {
        for key in root.keys.sorted() where !allowedRootKeys.contains(key) {
            ctx.warning(key, "未知顶层字段 \"\(key)\"，已忽略")
        }

        // 1. schemaVersion
        let schemaVersion: Int
        if let rawVer = root["schemaVersion"] {
            if let intVer = asInt(rawVer) {
                schemaVersion = intVer
            } else {
                ctx.error("schemaVersion", "必须是整数")
                schemaVersion = KeymoteProfile.currentSchemaVersion
            }
        } else {
            schemaVersion = KeymoteProfile.currentSchemaVersion
        }

        // 2. extends ("builtin:default" | "none")
        var extendsBuiltin = true
        if let rawExtends = root["extends"] {
            if let str = rawExtends as? String {
                switch str {
                case "builtin:default":
                    extendsBuiltin = true
                case "none":
                    extendsBuiltin = false
                default:
                    ctx.error("extends", "不支持的继承基线 \"\(str)\"（仅支持 \"builtin:default\" 或 \"none\"）")
                }
            } else {
                ctx.error("extends", "必须是字符串（\"builtin:default\" 或 \"none\"）")
            }
        }

        var profile = KeymoteProfile.builtinDefault()
        profile.schemaVersion = schemaVersion
        if !extendsBuiltin {
            profile.keymap = Keymap(
                schemaVersion: schemaVersion,
                timing: TimingConfig(),
                baseLayerID: .base,
                layerOrder: [],
                layers: [:],
                appRules: []
            )
        }

        // 3. timing (partial overlay)
        if let rawTiming = root["timing"] {
            if let dict = rawTiming as? [String: Any] {
                applyTimingOverlay(dict, into: &profile.keymap.timing, ctx: &ctx)
            } else {
                ctx.error("timing", "必须是对象")
            }
        }

        // 4. motion (partial overlay; resolved before binding expansion so default curves propagate)
        if let rawMotion = root["motion"] {
            if let dict = rawMotion as? [String: Any] {
                applyMotionOverlay(dict, into: &profile.motion, ctx: &ctx)
            } else {
                ctx.error("motion", "必须是对象")
            }
        }

        // Propagate global motion defaults to inherited built-in layers before applying user overrides
        if extendsBuiltin && profile.motion != .default {
            for (layerID, var layer) in profile.keymap.layers {
                for (key, var behavior) in layer.bindings {
                    if case .continuous(let continuous) = behavior.hold {
                        switch continuous {
                        case .movePointer(let dir, let p) where p == .default:
                            behavior.hold = .continuous(.movePointer(dir, profile: profile.motion.pointer))
                        case .smoothScroll(let dir, let s) where s == .default:
                            behavior.hold = .continuous(.smoothScroll(dir, profile: profile.motion.scroll))
                        default:
                            break
                        }
                        layer.bindings[key] = behavior
                    }
                }
                profile.keymap.layers[layerID] = layer
            }
        }

        // 5. baseLayer
        if let rawBase = root["baseLayer"] {
            if let str = rawBase as? String, !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                profile.keymap.baseLayerID = LayerID(str)
            } else {
                ctx.error("baseLayer", "必须是非空字符串")
            }
        }

        // 6. templates
        var templates: [String: [KeyID: BindingPatch]] = [:]
        if let rawTemplates = root["templates"] {
            if let dict = rawTemplates as? [String: Any] {
                for name in dict.keys.sorted() {
                    let tPath = "templates.\(name)"
                    if let bindingsObj = dict[name] as? [String: Any] {
                        templates[name] = parseBindingsMap(bindingsObj, path: tPath, defaultMotion: profile.motion, ctx: &ctx)
                    } else {
                        ctx.error(tPath, "模板值必须是 { KeyID: KeyBehavior | null } 对象")
                    }
                }
            } else {
                ctx.error("templates", "必须是对象")
            }
        }

        // 7. layers (incremental patch / new / delete via null)
        var deletedLayers = Set<LayerID>()
        if let rawLayers = root["layers"] {
            if let dict = rawLayers as? [String: Any] {
                for rawLayerID in dict.keys.sorted() {
                    let layerID = LayerID(rawLayerID)
                    let layerPath = "layers.\(rawLayerID)"
                    let rawVal = dict[rawLayerID]

                    if rawVal is NSNull {
                        profile.keymap.layers.removeValue(forKey: layerID)
                        deletedLayers.insert(layerID)
                        continue
                    }

                    guard let layerObj = rawVal as? [String: Any] else {
                        ctx.error(layerPath, "层定义必须是对象或 null")
                        continue
                    }

                    let allowedLayerKeys: Set<String> = ["name", "accentHex", "replace", "useTemplates", "bindings"]
                    for k in layerObj.keys.sorted() where !allowedLayerKeys.contains(k) {
                        ctx.warning("\(layerPath).\(k)", "未知层字段 \"\(k)\"，已忽略")
                    }

                    let existing = profile.keymap.layers[layerID]
                    var replaceAll = false
                    if let rawReplace = layerObj["replace"] {
                        if let b = asBool(rawReplace) {
                            replaceAll = b
                        } else {
                            ctx.error("\(layerPath).replace", "必须是布尔值")
                        }
                    }

                    var resolvedName = existing?.name ?? ""
                    if let rawName = layerObj["name"] {
                        if let s = rawName as? String {
                            resolvedName = s
                        } else {
                            ctx.error("\(layerPath).name", "必须是字符串")
                        }
                    } else if existing == nil {
                        resolvedName = rawLayerID
                    }

                    var resolvedAccent = existing?.accentHex
                    if let rawAccent = layerObj["accentHex"] {
                        if rawAccent is NSNull {
                            resolvedAccent = nil
                        } else if let s = rawAccent as? String {
                            resolvedAccent = s.isEmpty ? nil : s
                        } else {
                            ctx.error("\(layerPath).accentHex", "必须是字符串或 null")
                        }
                    }

                    var mergedBindings: [KeyID: KeyBehavior] = replaceAll ? [:] : (existing?.bindings ?? [:])

                    // Apply templates in listed order
                    if let rawUseTemplates = layerObj["useTemplates"] {
                        if let list = rawUseTemplates as? [Any] {
                            for (idx, item) in list.enumerated() {
                                guard let tName = item as? String else {
                                    ctx.error("\(layerPath).useTemplates[\(idx)]", "模板名必须是字符串")
                                    continue
                                }
                                guard let templateBindings = templates[tName] else {
                                    ctx.error("\(layerPath).useTemplates[\(idx)]", "引用的模板 \"\(tName)\" 未定义")
                                    continue
                                }
                                applyBindingPatches(templateBindings, into: &mergedBindings)
                            }
                        } else {
                            ctx.error("\(layerPath).useTemplates", "必须是字符串数组")
                        }
                    }

                    // Apply explicit layer bindings last (highest precedence)
                    if let rawBindings = layerObj["bindings"] {
                        if let bindingsObj = rawBindings as? [String: Any] {
                            let patches = parseBindingsMap(
                                bindingsObj,
                                path: "\(layerPath).bindings",
                                defaultMotion: profile.motion,
                                ctx: &ctx
                            )
                            applyBindingPatches(patches, into: &mergedBindings)
                        } else {
                            ctx.error("\(layerPath).bindings", "必须是对象")
                        }
                    }

                    profile.keymap.layers[layerID] = Layer(
                        id: layerID,
                        name: resolvedName,
                        accentHex: resolvedAccent,
                        bindings: mergedBindings
                    )
                }
            } else {
                ctx.error("layers", "必须是对象")
            }
        }

        // 8. layerOrder
        if let rawOrder = root["layerOrder"] {
            if let list = rawOrder as? [Any] {
                var parsedOrder: [LayerID] = []
                for (idx, item) in list.enumerated() {
                    if let str = item as? String, !str.isEmpty {
                        parsedOrder.append(LayerID(str))
                    } else {
                        ctx.error("layerOrder[\(idx)]", "必须是非空层 ID 字符串")
                    }
                }
                profile.keymap.layerOrder = parsedOrder
            } else {
                ctx.error("layerOrder", "必须是字符串数组")
            }
        } else if !deletedLayers.isEmpty {
            profile.keymap.layerOrder.removeAll { deletedLayers.contains($0) }
        }

        // 9. appRulesMode & appRules
        var appRulesMode = "replace"
        if let rawMode = root["appRulesMode"] {
            if let str = rawMode as? String, ["replace", "prepend", "append"].contains(str) {
                appRulesMode = str
            } else {
                ctx.error("appRulesMode", "仅支持 \"replace\" / \"prepend\" / \"append\"")
            }
        }
        if let rawRules = root["appRules"] {
            if let list = rawRules as? [Any] {
                var parsedRules: [AppLayerRule] = []
                for (idx, item) in list.enumerated() {
                    let rPath = "appRules[\(idx)]"
                    guard let obj = item as? [String: Any] else {
                        ctx.error(rPath, "必须是对象")
                        continue
                    }
                    guard let rawBundles = obj["bundleIDs"] as? [Any] else {
                        ctx.error("\(rPath).bundleIDs", "必须是字符串数组")
                        continue
                    }
                    var bundleIDs: [String] = []
                    for (bIdx, bItem) in rawBundles.enumerated() {
                        if let s = bItem as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            bundleIDs.append(s)
                        } else {
                            ctx.error("\(rPath).bundleIDs[\(bIdx)]", "必须是非空字符串")
                        }
                    }
                    let rawLayer = obj["layer"] ?? obj["layerID"]
                    guard let layerStr = rawLayer as? String, !layerStr.isEmpty else {
                        ctx.error("\(rPath).layer", "必须是非空层 ID 字符串")
                        continue
                    }
                    parsedRules.append(AppLayerRule(bundleIDs: bundleIDs, layerID: LayerID(layerStr)))
                }
                switch appRulesMode {
                case "prepend":
                    profile.keymap.appRules = parsedRules + profile.keymap.appRules
                case "append":
                    profile.keymap.appRules = profile.keymap.appRules + parsedRules
                default:
                    profile.keymap.appRules = parsedRules
                }
            } else {
                ctx.error("appRules", "必须是数组")
            }
        }

        // 10. toolFallbackKeys
        if let rawFallbacks = root["toolFallbackKeys"] {
            if let dict = rawFallbacks as? [String: Any] {
                for toolRaw in dict.keys.sorted() {
                    let fPath = "toolFallbackKeys.\(toolRaw)"
                    guard let keyList = dict[toolRaw] as? [Any] else {
                        ctx.error(fPath, "必须是 KeyID 字符串数组")
                        continue
                    }
                    var keySet = Set<KeyID>()
                    for (kIdx, item) in keyList.enumerated() {
                        if let s = item as? String, !s.isEmpty {
                            keySet.insert(KeyID(s))
                        } else {
                            ctx.error("\(fPath)[\(kIdx)]", "必须是非空按键名")
                        }
                    }
                    profile.toolFallbackKeys[ToolID(toolRaw)] = keySet
                }
            } else {
                ctx.error("toolFallbackKeys", "必须是对象")
            }
        }

        // 11. voice (static session timing only)
        if let rawVoice = root["voice"] {
            if let dict = rawVoice as? [String: Any] {
                applyVoiceTimingOverlay(dict, into: &profile.voiceTiming, ctx: &ctx)
            } else {
                ctx.error("voice", "必须是对象")
            }
        }

        // 12. tools (gridPointer / virtualKeyboard basic parameters)
        if let rawTools = root["tools"] {
            if let dict = rawTools as? [String: Any] {
                for toolKey in dict.keys.sorted() {
                    switch toolKey {
                    case "gridPointer":
                        if let gpDict = dict[toolKey] as? [String: Any] {
                            applyGridPointerOverlay(gpDict, into: &profile.gridPointer, ctx: &ctx)
                        } else {
                            ctx.error("tools.gridPointer", "必须是对象")
                        }
                    case "virtualKeyboard":
                        if let vkDict = dict[toolKey] as? [String: Any] {
                            applyVirtualKeyboardOverlay(vkDict, into: &profile.virtualKeyboard, ctx: &ctx)
                        } else {
                            ctx.error("tools.virtualKeyboard", "必须是对象")
                        }
                    default:
                        ctx.warning("tools.\(toolKey)", "未知工具配置 \"\(toolKey)\"，已忽略")
                    }
                }
            } else {
                ctx.error("tools", "必须是对象")
            }
        }

        return profile
    }

    // MARK: - Section Overlays

    private static func applyTimingOverlay(_ dict: [String: Any], into timing: inout TimingConfig, ctx: inout ParseContext) {
        let allowed: Set<String> = [
            "holdMs", "doubleTapWindowMs", "repeatDelayMs", "repeatIntervalMs",
            "transientTimeoutMs", "prefixHintDelayMs", "overlayIdleTimeoutMs",
        ]
        for k in dict.keys.sorted() where !allowed.contains(k) {
            ctx.warning("timing.\(k)", "未知字段 \"\(k)\"，已忽略")
        }
        if let v = dict["holdMs"] {
            if let n = asInt(v) { timing.holdMs = n } else { ctx.error("timing.holdMs", "必须是整数") }
        }
        if let v = dict["doubleTapWindowMs"] {
            if let n = asInt(v) { timing.doubleTapWindowMs = n } else { ctx.error("timing.doubleTapWindowMs", "必须是整数") }
        }
        if let v = dict["repeatDelayMs"] {
            if let n = asInt(v) { timing.repeatDelayMs = n } else { ctx.error("timing.repeatDelayMs", "必须是整数") }
        }
        if let v = dict["repeatIntervalMs"] {
            if let n = asInt(v) { timing.repeatIntervalMs = n } else { ctx.error("timing.repeatIntervalMs", "必须是整数") }
        }
        if let v = dict["transientTimeoutMs"] {
            if let n = asInt(v) { timing.transientTimeoutMs = n } else { ctx.error("timing.transientTimeoutMs", "必须是整数") }
        }
        if let v = dict["prefixHintDelayMs"] {
            if let n = asInt(v) { timing.prefixHintDelayMs = n } else { ctx.error("timing.prefixHintDelayMs", "必须是整数") }
        }
        if let v = dict["overlayIdleTimeoutMs"] {
            if let n = asInt(v) { timing.overlayIdleTimeoutMs = n } else { ctx.error("timing.overlayIdleTimeoutMs", "必须是整数") }
        }
    }

    private static func applyMotionOverlay(_ dict: [String: Any], into motion: inout MotionConfig, ctx: inout ParseContext) {
        for k in dict.keys.sorted() where k != "pointer" && k != "scroll" {
            ctx.warning("motion.\(k)", "未知字段 \"\(k)\"，已忽略")
        }
        if let rawPointer = dict["pointer"] {
            if let pDict = rawPointer as? [String: Any] {
                applyPointerProfileOverlay(pDict, into: &motion.pointer, path: "motion.pointer", ctx: &ctx)
            } else {
                ctx.error("motion.pointer", "必须是对象")
            }
        }
        if let rawScroll = dict["scroll"] {
            if let sDict = rawScroll as? [String: Any] {
                applyScrollProfileOverlay(sDict, into: &motion.scroll, path: "motion.scroll", ctx: &ctx)
            } else {
                ctx.error("motion.scroll", "必须是对象")
            }
        }
    }

    private static func applyPointerProfileOverlay(
        _ dict: [String: Any],
        into profile: inout PointerSpeedProfile,
        path: String,
        ctx: inout ParseContext
    ) {
        let allowed: Set<String> = [
            "initialNudgePt", "startSpeedPtPerSec", "maxSpeedPtPerSec", "rampDurationSec", "accelerationExponent",
        ]
        for k in dict.keys.sorted() where !allowed.contains(k) {
            ctx.warning("\(path).\(k)", "未知字段 \"\(k)\"，已忽略")
        }
        if let v = dict["initialNudgePt"] {
            if let d = asDouble(v) { profile.initialNudgePt = d } else { ctx.error("\(path).initialNudgePt", "必须是数字") }
        }
        if let v = dict["startSpeedPtPerSec"] {
            if let d = asDouble(v) { profile.startSpeedPtPerSec = d } else { ctx.error("\(path).startSpeedPtPerSec", "必须是数字") }
        }
        if let v = dict["maxSpeedPtPerSec"] {
            if let d = asDouble(v) { profile.maxSpeedPtPerSec = d } else { ctx.error("\(path).maxSpeedPtPerSec", "必须是数字") }
        }
        if let v = dict["rampDurationSec"] {
            if let d = asDouble(v) { profile.rampDurationSec = d } else { ctx.error("\(path).rampDurationSec", "必须是数字") }
        }
        if let v = dict["accelerationExponent"] {
            if let d = asDouble(v) { profile.accelerationExponent = d } else { ctx.error("\(path).accelerationExponent", "必须是数字") }
        }
    }

    private static func applyScrollProfileOverlay(
        _ dict: [String: Any],
        into profile: inout ScrollSpeedProfile,
        path: String,
        ctx: inout ParseContext
    ) {
        let allowed: Set<String> = [
            "initialNudgePx", "startSpeedPxPerSec", "maxSpeedPxPerSec", "rampDurationSec", "accelerationExponent", "invertDirection",
        ]
        for k in dict.keys.sorted() where !allowed.contains(k) {
            ctx.warning("\(path).\(k)", "未知字段 \"\(k)\"，已忽略")
        }
        if let v = dict["initialNudgePx"] {
            if let d = asDouble(v) { profile.initialNudgePx = d } else { ctx.error("\(path).initialNudgePx", "必须是数字") }
        }
        if let v = dict["startSpeedPxPerSec"] {
            if let d = asDouble(v) { profile.startSpeedPxPerSec = d } else { ctx.error("\(path).startSpeedPxPerSec", "必须是数字") }
        }
        if let v = dict["maxSpeedPxPerSec"] {
            if let d = asDouble(v) { profile.maxSpeedPxPerSec = d } else { ctx.error("\(path).maxSpeedPxPerSec", "必须是数字") }
        }
        if let v = dict["rampDurationSec"] {
            if let d = asDouble(v) { profile.rampDurationSec = d } else { ctx.error("\(path).rampDurationSec", "必须是数字") }
        }
        if let v = dict["accelerationExponent"] {
            if let d = asDouble(v) { profile.accelerationExponent = d } else { ctx.error("\(path).accelerationExponent", "必须是数字") }
        }
        if let v = dict["invertDirection"] {
            if let b = asBool(v) { profile.invertDirection = b } else { ctx.error("\(path).invertDirection", "必须是布尔值") }
        }
    }

    private static func applyVoiceTimingOverlay(
        _ dict: [String: Any],
        into voice: inout VoiceTimingConfig,
        ctx: inout ParseContext
    ) {
        let allowed: Set<String> = [
            "fallbackToSystemWhenUnavailable", "commitGraceMs", "drainTimeoutMs", "preRollMaxMs",
        ]
        for k in dict.keys.sorted() where !allowed.contains(k) {
            ctx.warning("voice.\(k)", "未知字段 \"\(k)\"（运行态麦源与增益由菜单栏管理，不在配置文件设置）")
        }
        if let v = dict["fallbackToSystemWhenUnavailable"] {
            if let b = asBool(v) { voice.fallbackToSystemWhenUnavailable = b } else { ctx.error("voice.fallbackToSystemWhenUnavailable", "必须是布尔值") }
        }
        if let v = dict["commitGraceMs"] {
            if let n = asInt(v) { voice.commitGraceMs = n } else { ctx.error("voice.commitGraceMs", "必须是整数") }
        }
        if let v = dict["drainTimeoutMs"] {
            if let n = asInt(v) { voice.drainTimeoutMs = n } else { ctx.error("voice.drainTimeoutMs", "必须是整数") }
        }
        if let v = dict["preRollMaxMs"] {
            if let n = asInt(v) { voice.preRollMaxMs = n } else { ctx.error("voice.preRollMaxMs", "必须是整数") }
        }
    }

    private static func applyGridPointerOverlay(
        _ dict: [String: Any],
        into grid: inout GridPointerConfig,
        ctx: inout ParseContext
    ) {
        let allowed: Set<String> = [
            "previewGroups", "actionCycle", "showGrid", "showDiagonals",
            "directClickKey", "directClickHoldCancelMs", "undoKey", "cancelKey",
            "switchActionKey", "nextActionAltKey", "prevActionAltKey", "nextMonitorKey",
            "levels",
        ]
        for k in dict.keys.sorted() where !allowed.contains(k) {
            ctx.warning("tools.gridPointer.\(k)", "未知字段 \"\(k)\"，已忽略")
        }
        if dict["levels"] != nil {
            ctx.warning("tools.gridPointer.levels", "自定义网格拓扑暂未在当前版本开放，已忽略并沿用内置 6 级四叉树")
        }
        if let v = dict["previewGroups"] {
            if let arr = v as? [Any] {
                var parsed: [Int] = []
                for (i, item) in arr.enumerated() {
                    if let n = asInt(item), n > 0 {
                        parsed.append(n)
                    } else {
                        ctx.error("tools.gridPointer.previewGroups[\(i)]", "必须是正整数")
                    }
                }
                grid.previewGroups = parsed
            } else {
                ctx.error("tools.gridPointer.previewGroups", "必须是正整数数组")
            }
        }
        if let v = dict["actionCycle"] {
            if let arr = v as? [Any] {
                var parsed: [GridClickAction] = []
                for (i, item) in arr.enumerated() {
                    if let str = item as? String, let act = GridClickAction(rawValue: str) {
                        parsed.append(act)
                    } else {
                        ctx.error("tools.gridPointer.actionCycle[\(i)]", "无效动作（可选：left / right / doubleLeft / moveOnly / drag）")
                    }
                }
                grid.actionCycle = parsed
            } else {
                ctx.error("tools.gridPointer.actionCycle", "必须是字符串数组")
            }
        }
        if let v = dict["showGrid"] {
            if let b = asBool(v) { grid.showGrid = b } else { ctx.error("tools.gridPointer.showGrid", "必须是布尔值") }
        }
        if let v = dict["showDiagonals"] {
            if let b = asBool(v) { grid.showDiagonals = b } else { ctx.error("tools.gridPointer.showDiagonals", "必须是布尔值") }
        }
        if let v = dict["directClickKey"] {
            if let s = v as? String, !s.isEmpty { grid.directClickKey = KeyID(s) } else { ctx.error("tools.gridPointer.directClickKey", "必须是非空按键名") }
        }
        if let v = dict["directClickHoldCancelMs"] {
            if let n = asInt(v) { grid.directClickHoldCancelMs = n } else { ctx.error("tools.gridPointer.directClickHoldCancelMs", "必须是整数") }
        }
        if let v = dict["undoKey"] {
            if let s = v as? String, !s.isEmpty { grid.undoKey = KeyID(s) } else { ctx.error("tools.gridPointer.undoKey", "必须是非空按键名") }
        }
        if let v = dict["cancelKey"] {
            if v is NSNull {
                grid.cancelKey = nil
            } else if let s = v as? String, !s.isEmpty {
                grid.cancelKey = KeyID(s)
            } else {
                ctx.error("tools.gridPointer.cancelKey", "必须是非空按键名或 null")
            }
        }
        if let v = dict["switchActionKey"] {
            if let s = v as? String, !s.isEmpty { grid.switchActionKey = KeyID(s) } else { ctx.error("tools.gridPointer.switchActionKey", "必须是非空按键名") }
        }
        if let v = dict["nextActionAltKey"] {
            if v is NSNull {
                grid.nextActionAltKey = nil
            } else if let s = v as? String, !s.isEmpty {
                grid.nextActionAltKey = KeyID(s)
            } else {
                ctx.error("tools.gridPointer.nextActionAltKey", "必须是非空按键名或 null")
            }
        }
        if let v = dict["prevActionAltKey"] {
            if v is NSNull {
                grid.prevActionAltKey = nil
            } else if let s = v as? String, !s.isEmpty {
                grid.prevActionAltKey = KeyID(s)
            } else {
                ctx.error("tools.gridPointer.prevActionAltKey", "必须是非空按键名或 null")
            }
        }
        if let v = dict["nextMonitorKey"] {
            if let s = v as? String, !s.isEmpty { grid.nextMonitorKey = KeyID(s) } else { ctx.error("tools.gridPointer.nextMonitorKey", "必须是非空按键名") }
        }
    }

    private static func applyVirtualKeyboardOverlay(
        _ dict: [String: Any],
        into vk: inout VirtualKeyboardConfig,
        ctx: inout ParseContext
    ) {
        let allowed: Set<String> = [
            "initialDockPosition", "initialRow", "initialCol",
            "directionHoldJumpMs", "okRepeatDelayMs", "okRepeatIntervalMs", "physicalHoldMs", "closeHoldDockMs",
            "closeKey", "confirmKey", "backspaceKey", "spaceKey", "returnKey", "prevPageKey", "nextPageKey",
            "backHoldModifier", "homeHoldModifier", "prevPageHoldModifier", "nextPageHoldModifier",
            "pages",
        ]
        for k in dict.keys.sorted() where !allowed.contains(k) {
            ctx.warning("tools.virtualKeyboard.\(k)", "未知字段 \"\(k)\"，已忽略")
        }
        if dict["pages"] != nil {
            ctx.warning("tools.virtualKeyboard.pages", "虚拟键盘自定义页与逐格编辑暂未在当前版本开放，已忽略并沿用内置 5 页正交布局")
        }
        if let v = dict["initialDockPosition"] {
            if let s = v as? String, let pos = VirtualKeyboardDockPosition(rawValue: s) {
                vk.initialDockPosition = pos
            } else {
                ctx.error("tools.virtualKeyboard.initialDockPosition", "可选值：bottom / top / left / right")
            }
        }
        if let v = dict["initialRow"] {
            if let n = asInt(v) { vk.initialRow = n } else { ctx.error("tools.virtualKeyboard.initialRow", "必须是整数") }
        }
        if let v = dict["initialCol"] {
            if let n = asInt(v) { vk.initialCol = n } else { ctx.error("tools.virtualKeyboard.initialCol", "必须是整数") }
        }
        if let v = dict["directionHoldJumpMs"] {
            if let n = asInt(v), n >= 1 { vk.directionHoldJumpMs = n } else { ctx.error("tools.virtualKeyboard.directionHoldJumpMs", "必须是正整数") }
        }
        if let v = dict["okRepeatDelayMs"] {
            if let n = asInt(v), n >= 1 { vk.okRepeatDelayMs = n } else { ctx.error("tools.virtualKeyboard.okRepeatDelayMs", "必须是正整数") }
        }
        if let v = dict["okRepeatIntervalMs"] {
            if let n = asInt(v), n >= 1 { vk.okRepeatIntervalMs = n } else { ctx.error("tools.virtualKeyboard.okRepeatIntervalMs", "必须是正整数") }
        }
        if let v = dict["physicalHoldMs"] {
            if let n = asInt(v), n >= 1 { vk.physicalHoldMs = n } else { ctx.error("tools.virtualKeyboard.physicalHoldMs", "必须是正整数") }
        }
        if let v = dict["closeHoldDockMs"] {
            if let n = asInt(v), n >= 1 { vk.closeHoldDockMs = n } else { ctx.error("tools.virtualKeyboard.closeHoldDockMs", "必须是正整数") }
        }
        if let v = dict["closeKey"] {
            if let s = v as? String, !s.isEmpty { vk.closeKey = KeyID(s) } else { ctx.error("tools.virtualKeyboard.closeKey", "必须是非空按键名") }
        }
        if let v = dict["confirmKey"] {
            if let s = v as? String, !s.isEmpty { vk.confirmKey = KeyID(s) } else { ctx.error("tools.virtualKeyboard.confirmKey", "必须是非空按键名") }
        }
        if let v = dict["backspaceKey"] {
            if let s = v as? String, !s.isEmpty { vk.backspaceKey = KeyID(s) } else { ctx.error("tools.virtualKeyboard.backspaceKey", "必须是非空按键名") }
        }
        if let v = dict["spaceKey"] {
            if let s = v as? String, !s.isEmpty { vk.spaceKey = KeyID(s) } else { ctx.error("tools.virtualKeyboard.spaceKey", "必须是非空按键名") }
        }
        if let v = dict["returnKey"] {
            if let s = v as? String, !s.isEmpty { vk.returnKey = KeyID(s) } else { ctx.error("tools.virtualKeyboard.returnKey", "必须是非空按键名") }
        }
        if let v = dict["prevPageKey"] {
            if let s = v as? String, !s.isEmpty { vk.prevPageKey = KeyID(s) } else { ctx.error("tools.virtualKeyboard.prevPageKey", "必须是非空按键名") }
        }
        if let v = dict["nextPageKey"] {
            if let s = v as? String, !s.isEmpty { vk.nextPageKey = KeyID(s) } else { ctx.error("tools.virtualKeyboard.nextPageKey", "必须是非空按键名") }
        }
        if let v = dict["backHoldModifier"] {
            if let s = v as? String, let m = KeyChordDSL.parseModifier(s) {
                vk.backHoldModifier = m
            } else {
                ctx.error("tools.virtualKeyboard.backHoldModifier", "无效修饰键名")
            }
        }
        if let v = dict["homeHoldModifier"] {
            if let s = v as? String, let m = KeyChordDSL.parseModifier(s) {
                vk.homeHoldModifier = m
            } else {
                ctx.error("tools.virtualKeyboard.homeHoldModifier", "无效修饰键名")
            }
        }
        if let v = dict["prevPageHoldModifier"] {
            if let s = v as? String, let m = KeyChordDSL.parseModifier(s) {
                vk.prevPageHoldModifier = m
            } else {
                ctx.error("tools.virtualKeyboard.prevPageHoldModifier", "无效修饰键名")
            }
        }
        if let v = dict["nextPageHoldModifier"] {
            if let s = v as? String, let m = KeyChordDSL.parseModifier(s) {
                vk.nextPageHoldModifier = m
            } else {
                ctx.error("tools.virtualKeyboard.nextPageHoldModifier", "无效修饰键名")
            }
        }
    }

    // MARK: - Bindings, HoldAction & Action Parsers

    private static func parseBindingsMap(
        _ dict: [String: Any],
        path: String,
        defaultMotion: MotionConfig,
        ctx: inout ParseContext
    ) -> [KeyID: BindingPatch] {
        var result: [KeyID: BindingPatch] = [:]
        for rawKey in dict.keys.sorted() {
            let keyPath = "\(path).\(rawKey)"
            let keyID = KeyID(rawKey)
            let rawVal = dict[rawKey]
            if rawVal is NSNull {
                result[keyID] = .remove
                continue
            }
            guard let obj = rawVal as? [String: Any] else {
                ctx.error(keyPath, "键位绑定必须是对象或 null")
                continue
            }
            if let behavior = parseKeyBehavior(obj, path: keyPath, defaultMotion: defaultMotion, ctx: &ctx) {
                result[keyID] = .set(behavior, inheritsGlobalMotion: false)
            }
        }
        return result
    }

    private static func applyBindingPatches(_ patches: [KeyID: BindingPatch], into bindings: inout [KeyID: KeyBehavior]) {
        for (key, patch) in patches {
            switch patch {
            case .remove:
                bindings.removeValue(forKey: key)
            case .set(let behavior, _):
                if behavior.isEmpty {
                    bindings.removeValue(forKey: key)
                } else {
                    bindings[key] = behavior
                }
            }
        }
    }

    private static func parseKeyBehavior(
        _ dict: [String: Any],
        path: String,
        defaultMotion: MotionConfig,
        ctx: inout ParseContext
    ) -> KeyBehavior? {
        let allowed: Set<String> = ["tap", "doubleTap", "hold", "holdMs", "doubleTapWindowMs", "timing", "label", "hudLabel"]
        for k in dict.keys.sorted() where !allowed.contains(k) {
            ctx.warning("\(path).\(k)", "未知绑定字段 \"\(k)\"，已忽略")
        }

        var tap: Action?
        if let rawTap = dict["tap"], !(rawTap is NSNull) {
            tap = parseAction(rawTap, path: "\(path).tap", ctx: &ctx)
        }

        var doubleTap: Action?
        if let rawDT = dict["doubleTap"], !(rawDT is NSNull) {
            doubleTap = parseAction(rawDT, path: "\(path).doubleTap", ctx: &ctx)
        }

        var hold: HoldAction?
        if let rawHold = dict["hold"], !(rawHold is NSNull) {
            hold = parseHoldAction(rawHold, path: "\(path).hold", defaultMotion: defaultMotion, ctx: &ctx)
        }

        var holdMs: Int?
        var doubleTapWindowMs: Int?
        if let rawTiming = dict["timing"], !(rawTiming is NSNull) {
            if let tDict = rawTiming as? [String: Any] {
                if let h = tDict["holdMs"] {
                    if let n = asInt(h) { holdMs = n } else { ctx.error("\(path).timing.holdMs", "必须是整数") }
                }
                if let dt = tDict["doubleTapWindowMs"] {
                    if let n = asInt(dt) { doubleTapWindowMs = n } else { ctx.error("\(path).timing.doubleTapWindowMs", "必须是整数") }
                }
            } else {
                ctx.error("\(path).timing", "必须是对象")
            }
        }
        if let h = dict["holdMs"], !(h is NSNull) {
            if let n = asInt(h) { holdMs = n } else { ctx.error("\(path).holdMs", "必须是整数") }
        }
        if let dt = dict["doubleTapWindowMs"], !(dt is NSNull) {
            if let n = asInt(dt) { doubleTapWindowMs = n } else { ctx.error("\(path).doubleTapWindowMs", "必须是整数") }
        }

        let timing: TimingOverride? = (holdMs != nil || doubleTapWindowMs != nil)
            ? TimingOverride(holdMs: holdMs, doubleTapWindowMs: doubleTapWindowMs)
            : nil

        var label: String?
        if let rawLabel = dict["label"] ?? dict["hudLabel"], !(rawLabel is NSNull) {
            if let s = rawLabel as? String {
                label = s
            } else {
                ctx.error("\(path).label", "必须是字符串")
            }
        }

        return KeyBehavior(tap: tap, doubleTap: doubleTap, hold: hold, timing: timing, hudLabel: label)
    }

    private static func parseHoldAction(
        _ raw: Any,
        path: String,
        defaultMotion: MotionConfig,
        ctx: inout ParseContext
    ) -> HoldAction? {
        if let str = raw as? String {
            if let continuous = parseContinuousShorthand(str, path: path, defaultMotion: defaultMotion, ctx: &ctx) {
                return .continuous(continuous)
            }
            if let action = parseAction(str, path: path, ctx: &ctx) {
                return .trigger(action)
            }
            return nil
        }

        guard let obj = raw as? [String: Any] else {
            ctx.error(path, "hold 必须是字符串简写或对象")
            return nil
        }

        if let mode = obj["mode"] as? String {
            switch mode {
            case "trigger":
                guard let rawAction = obj["action"] else {
                    ctx.error("\(path).action", "trigger 模式必须提供 action")
                    return nil
                }
                guard let action = parseAction(rawAction, path: "\(path).action", ctx: &ctx) else { return nil }
                return .trigger(action)

            case "repeat":
                guard let rawAction = obj["action"] else {
                    ctx.error("\(path).action", "repeat 模式必须提供 action")
                    return nil
                }
                guard let action = parseAction(rawAction, path: "\(path).action", ctx: &ctx) else { return nil }
                var fireOnDown = true
                if let rawFOD = obj["fireOnDown"] {
                    if let b = asBool(rawFOD) { fireOnDown = b } else { ctx.error("\(path).fireOnDown", "必须是布尔值") }
                }
                var delayMs: Int?
                if let rawDelay = obj["delayMs"] {
                    if let n = asInt(rawDelay) { delayMs = n } else { ctx.error("\(path).delayMs", "必须是整数") }
                }
                var intervalMs: Int?
                if let rawInterval = obj["intervalMs"] {
                    if let n = asInt(rawInterval) { intervalMs = n } else { ctx.error("\(path).intervalMs", "必须是整数") }
                }
                return .repeat(action, fireOnDown: fireOnDown, delayMs: delayMs, intervalMs: intervalMs)

            case "continuous":
                guard let continuous = parseContinuousObject(obj, path: path, defaultMotion: defaultMotion, ctx: &ctx) else {
                    return nil
                }
                return .continuous(continuous)

            default:
                ctx.error("\(path).mode", "未知长按模式 \"\(mode)\"（可选：trigger / repeat / continuous）")
                return nil
            }
        }

        // If `mode` is omitted, check if it's a continuous type directly or a regular Action object
        if let typeStr = obj["type"] as? String,
           ["movePointer", "smoothScroll", "voicePushToTalk", "holdChord", "peekOverview"].contains(typeStr) {
            guard let continuous = parseContinuousObject(obj, path: path, defaultMotion: defaultMotion, ctx: &ctx) else {
                return nil
            }
            return .continuous(continuous)
        }

        if let action = parseAction(obj, path: path, ctx: &ctx) {
            return .trigger(action)
        }
        return nil
    }

    private static func parseContinuousShorthand(
        _ str: String,
        path: String,
        defaultMotion: MotionConfig,
        ctx: inout ParseContext
    ) -> ContinuousAction? {
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "peekOverview" {
            return .peekOverview
        }
        guard let colonIdx = trimmed.firstIndex(of: ":") else {
            return nil
        }
        let prefix = String(trimmed[..<colonIdx])
        let value = String(trimmed[trimmed.index(after: colonIdx)...])
        switch prefix {
        case "movePointer":
            guard let dir = Direction2D(rawValue: value) else {
                ctx.error(path, "无效指针方向 \"\(value)\"（可选：up / down / left / right）")
                return nil
            }
            return .movePointer(dir, profile: defaultMotion.pointer)
        case "smoothScroll":
            guard let dir = ScrollDirection(rawValue: value) else {
                ctx.error(path, "无效滚轮方向 \"\(value)\"（可选：up / down / left / right）")
                return nil
            }
            return .smoothScroll(dir, profile: defaultMotion.scroll)
        case "voicePTT", "voicePushToTalk":
            switch KeyChordDSL.parseChord(value) {
            case .success(let chord): return .voicePushToTalk(chord)
            case .failure(let err):
                ctx.error(path, err.message)
                return nil
            }
        case "holdChord":
            switch KeyChordDSL.parseChord(value) {
            case .success(let chord): return .holdChord(chord)
            case .failure(let err):
                ctx.error(path, err.message)
                return nil
            }
        default:
            return nil
        }
    }

    private static func parseContinuousObject(
        _ obj: [String: Any],
        path: String,
        defaultMotion: MotionConfig,
        ctx: inout ParseContext
    ) -> ContinuousAction? {
        guard let typeStr = obj["type"] as? String else {
            ctx.error("\(path).type", "continuous 模式必须指定 type")
            return nil
        }
        switch typeStr {
        case "movePointer":
            guard let dirStr = obj["direction"] as? String, let dir = Direction2D(rawValue: dirStr) else {
                ctx.error("\(path).direction", "必须是 up / down / left / right")
                return nil
            }
            var profile = defaultMotion.pointer
            if let rawProfile = obj["profile"] {
                if let pDict = rawProfile as? [String: Any] {
                    applyPointerProfileOverlay(pDict, into: &profile, path: "\(path).profile", ctx: &ctx)
                } else {
                    ctx.error("\(path).profile", "必须是对象")
                }
            }
            return .movePointer(dir, profile: profile)

        case "smoothScroll":
            guard let dirStr = obj["direction"] as? String, let dir = ScrollDirection(rawValue: dirStr) else {
                ctx.error("\(path).direction", "必须是 up / down / left / right")
                return nil
            }
            var profile = defaultMotion.scroll
            if let rawProfile = obj["profile"] {
                if let sDict = rawProfile as? [String: Any] {
                    applyScrollProfileOverlay(sDict, into: &profile, path: "\(path).profile", ctx: &ctx)
                } else {
                    ctx.error("\(path).profile", "必须是对象")
                }
            }
            return .smoothScroll(dir, profile: profile)

        case "voicePushToTalk", "voicePTT":
            guard let chordStr = obj["chord"] as? String else {
                ctx.error("\(path).chord", "必须提供快捷键字符串")
                return nil
            }
            switch KeyChordDSL.parseChord(chordStr) {
            case .success(let chord): return .voicePushToTalk(chord)
            case .failure(let err):
                ctx.error("\(path).chord", err.message)
                return nil
            }

        case "holdChord":
            guard let chordStr = obj["chord"] as? String else {
                ctx.error("\(path).chord", "必须提供快捷键字符串")
                return nil
            }
            switch KeyChordDSL.parseChord(chordStr) {
            case .success(let chord): return .holdChord(chord)
            case .failure(let err):
                ctx.error("\(path).chord", err.message)
                return nil
            }

        case "peekOverview":
            return .peekOverview

        default:
            ctx.error("\(path).type", "未知持续动作类型 \"\(typeStr)\"")
            return nil
        }
    }

    private static func parseAction(_ raw: Any, path: String, ctx: inout ParseContext) -> Action? {
        if let str = raw as? String {
            return parseActionShorthand(str, path: path, ctx: &ctx)
        }
        guard let obj = raw as? [String: Any] else {
            ctx.error(path, "动作必须是字符串简写或对象")
            return nil
        }
        guard let typeStr = obj["type"] as? String else {
            ctx.error("\(path).type", "动作对象必须包含 type 字段")
            return nil
        }

        switch typeStr {
        case "key", "keyChord":
            guard let chordStr = obj["chord"] as? String else {
                ctx.error("\(path).chord", "key 动作必须提供 chord 字符串")
                return nil
            }
            switch KeyChordDSL.parseChord(chordStr) {
            case .success(let chord): return .input(.keyChord(chord))
            case .failure(let err):
                ctx.error("\(path).chord", err.message)
                return nil
            }

        case "mouse", "mouseClick":
            guard let btnStr = obj["button"] as? String, let btn = MouseButton(rawValue: btnStr) else {
                ctx.error("\(path).button", "mouse 动作的 button 必须是 left / right / middle")
                return nil
            }
            return .input(.mouseClick(btn))

        case "scroll", "scrollStep":
            guard let dirStr = obj["direction"] as? String, let dir = ScrollDirection(rawValue: dirStr) else {
                ctx.error("\(path).direction", "direction 必须是 up / down / left / right")
                return nil
            }
            guard let pixels = asInt(obj["pixels"]) else {
                ctx.error("\(path).pixels", "pixels 必须是整数")
                return nil
            }
            return .input(.scrollStep(dir, pixels: pixels))

        case "media", "mediaKey":
            guard let keyStr = obj["key"] as? String, let media = MediaKey(rawValue: keyStr) else {
                ctx.error("\(path).key", "未知媒体键（可选：volumeUp / volumeDown / mute / brightnessUp / brightnessDown / playPause / nextTrack / previousTrack）")
                return nil
            }
            return .input(.mediaKey(media))

        case "os":
            guard let name = obj["name"] as? String else {
                ctx.error("\(path).name", "os 动作必须提供 name 字段")
                return nil
            }
            guard let osAct = parseSimpleOSAction(name) else {
                ctx.error("\(path).name", "未知原生系统动作 \"\(name)\"")
                return nil
            }
            return .os(osAct)

        case "voiceToggle":
            guard let chordStr = obj["chord"] as? String else {
                ctx.error("\(path).chord", "voiceToggle 必须提供 chord 字符串")
                return nil
            }
            switch KeyChordDSL.parseChord(chordStr) {
            case .success(let chord): return .os(.voiceToggle(chord))
            case .failure(let err):
                ctx.error("\(path).chord", err.message)
                return nil
            }

        case "setVoiceMic", "setVoiceMicSource":
            if let srcStr = obj["source"] as? String {
                switch srcStr {
                case "systemDefault": return .os(.setVoiceMicSource(.systemDefault))
                case "remoteMic": return .os(.setVoiceMicSource(.remoteMic))
                default:
                    ctx.error("\(path).source", "source 可选值：systemDefault / remoteMic；指定物理麦请填 deviceUID 与 deviceName")
                    return nil
                }
            }
            if let uid = obj["deviceUID"] as? String, !uid.isEmpty {
                let name = (obj["deviceName"] as? String) ?? uid
                return .os(.setVoiceMicSource(.audioDevice(uid: uid, name: name)))
            }
            ctx.error(path, "setVoiceMic 必须提供 source 或 deviceUID")
            return nil

        case "activateApp":
            guard let bundleID = obj["bundleID"] as? String, !bundleID.isEmpty else {
                ctx.error("\(path).bundleID", "activateApp 必须提供非空 bundleID")
                return nil
            }
            return .os(.activateApp(bundleID: bundleID))

        case "runCommand":
            guard let executable = obj["executable"] as? String, !executable.isEmpty else {
                ctx.error("\(path).executable", "runCommand 必须提供非空 executable 路径")
                return nil
            }
            var args: [String] = []
            if let rawArgs = obj["arguments"] {
                if let arr = rawArgs as? [Any] {
                    for (i, item) in arr.enumerated() {
                        if let s = item as? String {
                            args.append(s)
                        } else {
                            ctx.error("\(path).arguments[\(i)]", "参数必须是字符串")
                        }
                    }
                } else {
                    ctx.error("\(path).arguments", "arguments 必须是字符串数组")
                }
            }
            let label = obj["label"] as? String
            return .os(.runCommand(CommandSpec(executable: executable, arguments: args, label: label)))

        case "setLayer":
            guard let layer = obj["layer"] as? String, !layer.isEmpty else {
                ctx.error("\(path).layer", "setLayer 必须提供 layer 字符串")
                return nil
            }
            return .engine(.setLayer(LayerID(layer)))

        case "toggleLayer":
            guard let layer = obj["layer"] as? String, !layer.isEmpty else {
                ctx.error("\(path).layer", "toggleLayer 必须提供 layer 字符串")
                return nil
            }
            return .engine(.toggleLayer(LayerID(layer)))

        case "cycleLayer":
            let step = asInt(obj["step"]) ?? 1
            return .engine(.cycleLayer(step: step))

        case "clearLockedLayer", "clearLayer":
            return .engine(.clearLockedLayer)

        case "pushTransient":
            guard let layer = obj["layer"] as? String, !layer.isEmpty else {
                ctx.error("\(path).layer", "pushTransient 必须提供 layer 字符串")
                return nil
            }
            let timeoutMs: Int?
            if let rawT = obj["timeoutMs"] {
                if let n = asInt(rawT) {
                    timeoutMs = n
                } else {
                    ctx.error("\(path).timeoutMs", "timeoutMs 必须是整数")
                    timeoutMs = nil
                }
            } else {
                timeoutMs = nil
            }
            return .engine(.pushTransient(LayerID(layer), timeoutMs: timeoutMs))

        case "popTransient":
            return .engine(.popTransient)

        case "toggleOverview", "overview":
            return .engine(.toggleOverview)

        case "openTool":
            guard let tool = obj["tool"] as? String, !tool.isEmpty else {
                ctx.error("\(path).tool", "openTool 必须提供 tool 字符串")
                return nil
            }
            return .engine(.openTool(ToolID(tool)))

        case "resetAll":
            return .engine(.resetAll)

        case "macro":
            guard let rawSteps = obj["steps"] as? [Any] else {
                ctx.error("\(path).steps", "macro 必须提供 steps 数组")
                return nil
            }
            var defaultDelayMs = 16
            if let rawDelay = obj["defaultDelayMs"] {
                if let n = asInt(rawDelay) { defaultDelayMs = n } else { ctx.error("\(path).defaultDelayMs", "必须是整数") }
            }
            let label = obj["label"] as? String
            var steps: [MacroStep] = []
            for (idx, rawStep) in rawSteps.enumerated() {
                let sPath = "\(path).steps[\(idx)]"
                if let stepObj = rawStep as? [String: Any], let delayVal = stepObj["delayMs"] {
                    if let ms = asInt(delayVal) {
                        steps.append(.delay(ms: ms))
                    } else {
                        ctx.error("\(sPath).delayMs", "delayMs 必须是整数")
                    }
                    continue
                }
                guard let stepAction = parseAction(rawStep, path: sPath, ctx: &ctx) else { continue }
                switch stepAction {
                case .input(let inp):
                    steps.append(.input(inp))
                case .os(let os):
                    steps.append(.os(os))
                case .engine:
                    ctx.error(sPath, "macro 步骤不支持 engine 类调度动作")
                case .macro:
                    ctx.error(sPath, "macro 步骤不允许嵌套 macro")
                }
            }
            return .macro(MacroAction(steps: steps, defaultDelayMs: defaultDelayMs, label: label))

        default:
            ctx.error("\(path).type", "未知动作类型 \"\(typeStr)\"")
            return nil
        }
    }

    private static func parseActionShorthand(_ raw: String, path: String, ctx: inout ParseContext) -> Action? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed {
        case "overview", "toggleOverview": return .engine(.toggleOverview)
        case "clearLayer", "clearLockedLayer": return .engine(.clearLockedLayer)
        case "popTransient": return .engine(.popTransient)
        case "resetAll": return .engine(.resetAll)
        default: break
        }

        guard let colonIdx = trimmed.firstIndex(of: ":") else {
            ctx.error(path, "无效动作简写 \"\(trimmed)\"（格式如 \"key:cmd+w\"、\"mouse:left\"、\"os:missionControl\"）")
            return nil
        }
        let prefix = String(trimmed[..<colonIdx])
        let value = String(trimmed[trimmed.index(after: colonIdx)...])

        switch prefix {
        case "key":
            switch KeyChordDSL.parseChord(value) {
            case .success(let chord): return .input(.keyChord(chord))
            case .failure(let err):
                ctx.error(path, err.message)
                return nil
            }
        case "mouse":
            guard let btn = MouseButton(rawValue: value) else {
                ctx.error(path, "无效鼠标按键 \"\(value)\"（可选：left / right / middle）")
                return nil
            }
            return .input(.mouseClick(btn))
        case "media":
            guard let media = MediaKey(rawValue: value) else {
                ctx.error(path, "无效媒体键 \"\(value)\"")
                return nil
            }
            return .input(.mediaKey(media))
        case "os":
            guard let osAct = parseSimpleOSAction(value) else {
                ctx.error(path, "无效原生系统动作 \"\(value)\"")
                return nil
            }
            return .os(osAct)
        case "voiceToggle":
            switch KeyChordDSL.parseChord(value) {
            case .success(let chord): return .os(.voiceToggle(chord))
            case .failure(let err):
                ctx.error(path, err.message)
                return nil
            }
        case "setVoiceMic":
            switch value {
            case "systemDefault": return .os(.setVoiceMicSource(.systemDefault))
            case "remoteMic": return .os(.setVoiceMicSource(.remoteMic))
            default:
                ctx.error(path, "setVoiceMic 简写仅支持 systemDefault / remoteMic")
                return nil
            }
        case "app":
            guard !value.isEmpty else {
                ctx.error(path, "app 简写缺少 bundleID")
                return nil
            }
            return .os(.activateApp(bundleID: value))
        case "layer":
            guard !value.isEmpty else {
                ctx.error(path, "layer 简写缺少目标层 ID")
                return nil
            }
            return .engine(.setLayer(LayerID(value)))
        case "toggleLayer":
            guard !value.isEmpty else {
                ctx.error(path, "toggleLayer 简写缺少目标层 ID")
                return nil
            }
            return .engine(.toggleLayer(LayerID(value)))
        case "cycleLayer":
            switch value {
            case "next": return .engine(.cycleLayer(step: 1))
            case "prev": return .engine(.cycleLayer(step: -1))
            default:
                if let n = Int(value), n != 0 {
                    return .engine(.cycleLayer(step: n))
                }
                ctx.error(path, "cycleLayer 简写仅支持 next / prev 或非零整数")
                return nil
            }
        case "transient":
            guard !value.isEmpty else {
                ctx.error(path, "transient 简写缺少目标层 ID")
                return nil
            }
            return .engine(.pushTransient(LayerID(value), timeoutMs: nil))
        case "tool":
            guard !value.isEmpty else {
                ctx.error(path, "tool 简写缺少工具 ID")
                return nil
            }
            return .engine(.openTool(ToolID(value)))
        default:
            ctx.error(path, "未知动作前缀 \"\(prefix):\"（来源：\"\(trimmed)\"）")
            return nil
        }
    }

    private static func parseSimpleOSAction(_ name: String) -> OSAction? {
        switch name {
        case "missionControl": return .missionControl
        case "showDesktop": return .showDesktop
        case "appExpose": return .appExpose
        case "launchpad": return .launchpad
        case "screenshotToolbar": return .screenshotToolbar
        case "switchInputSource": return .switchInputSource
        case "cycleVoiceMicSource": return .cycleVoiceMicSource
        default: return nil
        }
    }

    // MARK: - Export Encoders (Flat DSL)

    private static func encodeKeyBehavior(_ b: KeyBehavior, defaultMotion: MotionConfig) -> [String: Any] {
        var obj: [String: Any] = [:]
        if let tap = b.tap {
            obj["tap"] = encodeAction(tap)
        }
        if let dt = b.doubleTap {
            obj["doubleTap"] = encodeAction(dt)
        }
        if let hold = b.hold {
            obj["hold"] = encodeHoldAction(hold, defaultMotion: defaultMotion)
        }
        if let holdMs = b.timing?.holdMs {
            obj["holdMs"] = holdMs
        }
        if let dtMs = b.timing?.doubleTapWindowMs {
            obj["doubleTapWindowMs"] = dtMs
        }
        if let label = b.hudLabel, !label.isEmpty {
            obj["label"] = label
        }
        return obj
    }

    private static func encodeHoldAction(_ hold: HoldAction, defaultMotion: MotionConfig) -> Any {
        switch hold {
        case .trigger(let action):
            return encodeAction(action)
        case .repeat(let action, let fireOnDown, let delayMs, let intervalMs):
            var obj: [String: Any] = [
                "mode": "repeat",
                "action": encodeAction(action),
                "fireOnDown": fireOnDown,
            ]
            if let delayMs { obj["delayMs"] = delayMs }
            if let intervalMs { obj["intervalMs"] = intervalMs }
            return obj
        case .continuous(let continuous):
            switch continuous {
            case .movePointer(let dir, let profile):
                if profile == defaultMotion.pointer {
                    return "movePointer:\(dir.rawValue)"
                }
                return [
                    "mode": "continuous",
                    "type": "movePointer",
                    "direction": dir.rawValue,
                    "profile": encodePointerProfile(profile),
                ]
            case .smoothScroll(let dir, let profile):
                if profile == defaultMotion.scroll {
                    return "smoothScroll:\(dir.rawValue)"
                }
                return [
                    "mode": "continuous",
                    "type": "smoothScroll",
                    "direction": dir.rawValue,
                    "profile": encodeScrollProfile(profile),
                ]
            case .voicePushToTalk(let chord):
                return "voicePTT:\(KeyChordDSL.formatChord(chord))"
            case .holdChord(let chord):
                return "holdChord:\(KeyChordDSL.formatChord(chord))"
            case .peekOverview:
                return "peekOverview"
            }
        }
    }

    private static func encodeAction(_ action: Action) -> Any {
        switch action {
        case .input(let inp):
            switch inp {
            case .keyChord(let chord):
                return "key:\(KeyChordDSL.formatChord(chord))"
            case .mouseClick(let btn):
                return "mouse:\(btn.rawValue)"
            case .scrollStep(let dir, let pixels):
                return ["type": "scroll", "direction": dir.rawValue, "pixels": pixels]
            case .mediaKey(let key):
                return "media:\(key.rawValue)"
            }
        case .os(let os):
            switch os {
            case .missionControl: return "os:missionControl"
            case .showDesktop: return "os:showDesktop"
            case .appExpose: return "os:appExpose"
            case .launchpad: return "os:launchpad"
            case .screenshotToolbar: return "os:screenshotToolbar"
            case .switchInputSource: return "os:switchInputSource"
            case .cycleVoiceMicSource: return "os:cycleVoiceMicSource"
            case .voiceToggle(let chord):
                return "voiceToggle:\(KeyChordDSL.formatChord(chord))"
            case .setVoiceMicSource(let src):
                switch src {
                case .systemDefault: return "setVoiceMic:systemDefault"
                case .remoteMic: return "setVoiceMic:remoteMic"
                case .audioDevice(let uid, let name):
                    return ["type": "setVoiceMic", "deviceUID": uid, "deviceName": name]
                }
            case .activateApp(let bundleID):
                return "app:\(bundleID)"
            case .runCommand(let spec):
                var obj: [String: Any] = [
                    "type": "runCommand",
                    "executable": spec.executable,
                    "arguments": spec.arguments,
                ]
                if let label = spec.label { obj["label"] = label }
                return obj
            }
        case .engine(let eng):
            switch eng {
            case .setLayer(let id): return "layer:\(id.rawValue)"
            case .toggleLayer(let id): return "toggleLayer:\(id.rawValue)"
            case .cycleLayer(let step):
                if step == 1 { return "cycleLayer:next" }
                if step == -1 { return "cycleLayer:prev" }
                return ["type": "cycleLayer", "step": step]
            case .clearLockedLayer: return "clearLayer"
            case .pushTransient(let id, let timeoutMs):
                if let timeoutMs {
                    return ["type": "pushTransient", "layer": id.rawValue, "timeoutMs": timeoutMs]
                }
                return "transient:\(id.rawValue)"
            case .popTransient: return "popTransient"
            case .toggleOverview: return "overview"
            case .openTool(let id): return "tool:\(id.rawValue)"
            case .resetAll: return "resetAll"
            }
        case .macro(let macro):
            let encodedSteps: [Any] = macro.steps.map { step in
                switch step {
                case .input(let inp): return encodeAction(.input(inp))
                case .os(let os): return encodeAction(.os(os))
                case .delay(let ms): return ["delayMs": ms]
                }
            }
            var obj: [String: Any] = [
                "type": "macro",
                "defaultDelayMs": macro.defaultDelayMs,
                "steps": encodedSteps,
            ]
            if let label = macro.label { obj["label"] = label }
            return obj
        }
    }

    private static func encodePointerProfile(_ p: PointerSpeedProfile) -> [String: Any] {
        [
            "initialNudgePt": p.initialNudgePt,
            "startSpeedPtPerSec": p.startSpeedPtPerSec,
            "maxSpeedPtPerSec": p.maxSpeedPtPerSec,
            "rampDurationSec": p.rampDurationSec,
            "accelerationExponent": p.accelerationExponent,
        ]
    }

    private static func encodeScrollProfile(_ s: ScrollSpeedProfile) -> [String: Any] {
        [
            "initialNudgePx": s.initialNudgePx,
            "startSpeedPxPerSec": s.startSpeedPxPerSec,
            "maxSpeedPxPerSec": s.maxSpeedPxPerSec,
            "rampDurationSec": s.rampDurationSec,
            "accelerationExponent": s.accelerationExponent,
            "invertDirection": s.invertDirection,
        ]
    }

    private static func encodeGridPointerConfig(_ g: GridPointerConfig) -> [String: Any] {
        [
            "previewGroups": g.previewGroups,
            "actionCycle": g.actionCycle.map(\.rawValue),
            "showGrid": g.showGrid,
            "showDiagonals": g.showDiagonals,
            "directClickKey": g.directClickKey.rawValue,
            "directClickHoldCancelMs": g.directClickHoldCancelMs,
            "undoKey": g.undoKey.rawValue,
            "cancelKey": g.cancelKey?.rawValue ?? NSNull(),
            "switchActionKey": g.switchActionKey.rawValue,
            "nextActionAltKey": g.nextActionAltKey?.rawValue ?? NSNull(),
            "prevActionAltKey": g.prevActionAltKey?.rawValue ?? NSNull(),
            "nextMonitorKey": g.nextMonitorKey.rawValue,
        ]
    }

    private static func encodeVirtualKeyboardConfig(_ v: VirtualKeyboardConfig) -> [String: Any] {
        [
            "initialDockPosition": v.initialDockPosition.rawValue,
            "initialRow": v.initialRow,
            "initialCol": v.initialCol,
            "directionHoldJumpMs": v.directionHoldJumpMs,
            "okRepeatDelayMs": v.okRepeatDelayMs,
            "okRepeatIntervalMs": v.okRepeatIntervalMs,
            "physicalHoldMs": v.physicalHoldMs,
            "closeHoldDockMs": v.closeHoldDockMs,
            "closeKey": v.closeKey.rawValue,
            "confirmKey": v.confirmKey.rawValue,
            "backspaceKey": v.backspaceKey.rawValue,
            "spaceKey": v.spaceKey.rawValue,
            "returnKey": v.returnKey.rawValue,
            "prevPageKey": v.prevPageKey.rawValue,
            "nextPageKey": v.nextPageKey.rawValue,
            "backHoldModifier": KeyChordDSL.formatModifier(v.backHoldModifier),
            "homeHoldModifier": KeyChordDSL.formatModifier(v.homeHoldModifier),
            "prevPageHoldModifier": KeyChordDSL.formatModifier(v.prevPageHoldModifier),
            "nextPageHoldModifier": KeyChordDSL.formatModifier(v.nextPageHoldModifier),
        ]
    }

    // MARK: - Strict JSON Primitive Helpers (distinguish Bool vs NSNumber Int/Double)

    private static func asBool(_ value: Any?) -> Bool? {
        guard let num = value as? NSNumber else { return nil }
        if CFGetTypeID(num) == CFBooleanGetTypeID() {
            return num.boolValue
        }
        return nil
    }

    private static func asInt(_ value: Any?) -> Int? {
        guard let num = value as? NSNumber else { return nil }
        if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
        let d = num.doubleValue
        guard d.isFinite, floor(d) == d else { return nil }
        return num.intValue
    }

    private static func asDouble(_ value: Any?) -> Double? {
        guard let num = value as? NSNumber else { return nil }
        if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
        let d = num.doubleValue
        return d.isFinite ? d : nil
    }
}
