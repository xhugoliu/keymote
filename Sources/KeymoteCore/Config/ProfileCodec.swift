import Foundation

/// Decodes human-friendly JSONC external profiles, merges them onto built-in presets + shared templates,
/// validates semantics, and exports effective `KeymoteProfile` instances in the same flat JSON DSL.
public enum ProfileCodec {
    public static let schemaFilename = "keymote.schema.json"
    public static let defaultConfigFilename = "config.jsonc"

    /// Minimal incremental starter template created the first time a user clicks "Open Config" / "打开配置".
    public static var starterTemplateJSONC: String {
        starterTemplateJSONC(for: L10n.resolvedLanguage)
    }

    public static func starterTemplateJSONC(for language: ResolvedLanguage) -> String {
        switch language {
        case .en:
            return """
            {
              "$schema": "./\(schemaFilename)",
              "schemaVersion": \(KeymoteProfile.currentSchemaVersion),
              // Extends the built-in 3-layer preset (Window / Tab / Media + Grid Pointer + Virtual Keyboard).
              // Only specify your overrides; set "extends": "none" to build everything from scratch.
              "extends": "builtin:default",

              // Example 1: Customize HUD status pill placement or global pointer/scroll speed
              // "hud": {
              //   "pillPosition": "bottom"
              // },
              // "motion": {
              //   "pointer": { "maxSpeedPtPerSec": 1400 },
              //   "scroll": { "invertDirection": false }
              // },

              // Example 2: Share one Voice key hotkey across all layers via templates (supports *2 tap counts like fn*2)
              // "templates": {
              //   "myVoice": {
              //     "voice": {
              //       "tap": "voiceToggle:lopt+space",
              //       "doubleTap": "os:cycleVoiceMicSource",
              //       "hold": "voicePTT:ropt+space",
              //       "holdMs": 220,
              //       "doubleTapWindowMs": 200
              //     }
              //   }
              // },
              // "layers": {
              //   "window": { "useTemplates": ["myVoice"] },
              //   "tab": { "useTemplates": ["myVoice"] },
              //   "media": { "useTemplates": ["myVoice"] }
              // },

              // Example 3: Built-in rules auto-switch browsers -> tab and media players -> media.
              // Use "appRulesMode": "prepend" to add custom rules ahead of defaults, or "appRules": [] to disable.
              // "appRulesMode": "prepend",
              // "appRules": [
              //   {
              //     "bundleIDs": ["com.mitchellh.ghostty", "com.microsoft.VSCode"],
              //     "layer": "tab"
              //   }
              // ]
            }
            """
        case .zhHans:
            return """
            {
              "$schema": "./\(schemaFilename)",
              "schemaVersion": \(KeymoteProfile.currentSchemaVersion),
              // 默认继承内置 3 层预设（窗口 window / 标签 tab / 影音 media + 网格指针 + 虚拟键盘），仅需填写差异项；
              // 如需从零完全自定义，改为 "none"。
              "extends": "builtin:default",

              // 示例 1：微调全局鼠标光标、滚轮速度或状态胶囊位置（top / bottom / left / right / center，默认 bottom）
              // "hud": {
              //   "pillPosition": "bottom"
              // },
              // "motion": {
              //   "pointer": { "maxSpeedPtPerSec": 1400 },
              //   "scroll": { "invertDirection": false }
              // },

              // 示例 2：通过共享模板统一自定义语音输入法快捷键（支持单次组合键或 *2 连按，如 fn*2）
              // "templates": {
              //   "myVoice": {
              //     "voice": {
              //       "tap": "voiceToggle:lopt+space",
              //       "doubleTap": "os:cycleVoiceMicSource",
              //       "hold": "voicePTT:ropt+space",
              //       "holdMs": 220,
              //       "doubleTapWindowMs": 200
              //     }
              //   }
              // },
              // "layers": {
              //   "window": { "useTemplates": ["myVoice"] },
              //   "tab": { "useTemplates": ["myVoice"] },
              //   "media": { "useTemplates": ["myVoice"] }
              // },

              // 示例 3：内置已默认在主流浏览器切入 tab 层、主流影音应用切入 media 层；
              // 可用 "appRulesMode": "prepend" 追加个人应用规则（或设 "appRules": [] 关闭默认自动切层）
              // "appRulesMode": "prepend",
              // "appRules": [
              //   {
              //     "bundleIDs": ["com.mitchellh.ghostty", "com.microsoft.VSCode"],
              //     "layer": "tab"
              //   }
              // ]
            }
            """
        }
    }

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
                diagnostics: [ProfileDiagnostic(severity: .error, path: "", message: L10n.tr("diag.codec.rootMustBeObject"))]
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
            "hud": [
                "pillPosition": profile.hud.pillPosition.rawValue,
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
            if let icon = layer.icon, !icon.isEmpty {
                layerObj["icon"] = icon
            }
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
            "toolPalette": encodeToolPaletteConfig(profile.toolPalette),
            "appSwitcher": encodeAppSwitcherConfig(profile.appSwitcher),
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
        "timing", "motion", "hud", "templates", "layers", "appRulesMode", "appRules",
        "toolFallbackKeys", "voice", "tools",
    ]

    private static func parseAndMergeRoot(_ root: [String: Any], ctx: inout ParseContext) -> KeymoteProfile {
        for key in root.keys.sorted() where !allowedRootKeys.contains(key) {
            ctx.warning(key, L10n.tr("diag.codec.unknownTopField", key))
        }

        // 1. schemaVersion
        let schemaVersion: Int
        if let rawVer = root["schemaVersion"] {
            if let intVer = asInt(rawVer) {
                schemaVersion = intVer
            } else {
                ctx.error("schemaVersion", L10n.tr("diag.codec.mustBeInt"))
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
                    ctx.error("extends", L10n.tr("diag.codec.unsupportedExtends", str))
                }
            } else {
                ctx.error("extends", L10n.tr("diag.codec.extendsMustBeString"))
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
                ctx.error("timing", L10n.tr("diag.codec.mustBeObject"))
            }
        }

        // 4. motion (partial overlay; resolved before binding expansion so default curves propagate)
        if let rawMotion = root["motion"] {
            if let dict = rawMotion as? [String: Any] {
                applyMotionOverlay(dict, into: &profile.motion, ctx: &ctx)
            } else {
                ctx.error("motion", L10n.tr("diag.codec.mustBeObject"))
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
                ctx.error("baseLayer", L10n.tr("diag.codec.mustBeNonEmptyString"))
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
                        ctx.error(tPath, L10n.tr("diag.codec.templateValueMustBeObject"))
                    }
                }
            } else {
                ctx.error("templates", L10n.tr("diag.codec.mustBeObject"))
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
                        ctx.error(layerPath, L10n.tr("diag.codec.layerMustBeObjectOrNull"))
                        continue
                    }

                    let allowedLayerKeys: Set<String> = ["name", "icon", "accentHex", "replace", "useTemplates", "bindings"]
                    for k in layerObj.keys.sorted() where !allowedLayerKeys.contains(k) {
                        ctx.warning("\(layerPath).\(k)", L10n.tr("diag.codec.unknownLayerField", k))
                    }

                    let existing = profile.keymap.layers[layerID]
                    var replaceAll = false
                    if let rawReplace = layerObj["replace"] {
                        if let b = asBool(rawReplace) {
                            replaceAll = b
                        } else {
                            ctx.error("\(layerPath).replace", L10n.tr("diag.codec.mustBeBool"))
                        }
                    }

                    var resolvedName = existing?.name ?? ""
                    if let rawName = layerObj["name"] {
                        if let s = rawName as? String {
                            resolvedName = s
                        } else {
                            ctx.error("\(layerPath).name", L10n.tr("diag.codec.mustBeString"))
                        }
                    } else if existing == nil {
                        resolvedName = rawLayerID
                    }

                    var resolvedIcon = existing?.icon
                    if let rawIcon = layerObj["icon"] {
                        if rawIcon is NSNull {
                            resolvedIcon = nil
                        } else if let s = rawIcon as? String {
                            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                            resolvedIcon = trimmed.isEmpty ? nil : trimmed
                        } else {
                            ctx.error("\(layerPath).icon", L10n.tr("diag.codec.mustBeStringOrNull"))
                        }
                    }

                    var resolvedAccent = existing?.accentHex
                    if let rawAccent = layerObj["accentHex"] {
                        if rawAccent is NSNull {
                            resolvedAccent = nil
                        } else if let s = rawAccent as? String {
                            resolvedAccent = s.isEmpty ? nil : s
                        } else {
                            ctx.error("\(layerPath).accentHex", L10n.tr("diag.codec.mustBeStringOrNull"))
                        }
                    }

                    var mergedBindings: [KeyID: KeyBehavior] = replaceAll ? [:] : (existing?.bindings ?? [:])

                    // Apply templates in listed order
                    if let rawUseTemplates = layerObj["useTemplates"] {
                        if let list = rawUseTemplates as? [Any] {
                            for (idx, item) in list.enumerated() {
                                guard let tName = item as? String else {
                                    ctx.error("\(layerPath).useTemplates[\(idx)]", L10n.tr("diag.codec.templateNameMustBeString"))
                                    continue
                                }
                                guard let templateBindings = templates[tName] else {
                                    ctx.error("\(layerPath).useTemplates[\(idx)]", L10n.tr("diag.codec.undefinedTemplate", tName))
                                    continue
                                }
                                applyBindingPatches(templateBindings, into: &mergedBindings)
                            }
                        } else {
                            ctx.error("\(layerPath).useTemplates", L10n.tr("diag.codec.mustBeStringArray"))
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
                            ctx.error("\(layerPath).bindings", L10n.tr("diag.codec.mustBeObject"))
                        }
                    }

                    profile.keymap.layers[layerID] = Layer(
                        id: layerID,
                        name: resolvedName,
                        icon: resolvedIcon,
                        accentHex: resolvedAccent,
                        bindings: mergedBindings
                    )
                }
            } else {
                ctx.error("layers", L10n.tr("diag.codec.mustBeObject"))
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
                        ctx.error("layerOrder[\(idx)]", L10n.tr("diag.codec.mustBeNonEmptyLayerID"))
                    }
                }
                profile.keymap.layerOrder = parsedOrder
            } else {
                ctx.error("layerOrder", L10n.tr("diag.codec.mustBeStringArray"))
            }
        } else if !deletedLayers.isEmpty {
            profile.keymap.layerOrder.removeAll { deletedLayers.contains($0) }
        }

        // 9. appRulesMode & appRules
        // Prune inherited built-in rules pointing to layers the user explicitly deleted (`"media": null`),
        // while keeping validation strict if the user's own `appRules` reference a deleted/missing layer.
        if !deletedLayers.isEmpty {
            profile.keymap.appRules.removeAll { deletedLayers.contains($0.layerID) }
        }
        var appRulesMode = "replace"
        if let rawMode = root["appRulesMode"] {
            if let str = rawMode as? String, ["replace", "prepend", "append"].contains(str) {
                appRulesMode = str
            } else {
                ctx.error("appRulesMode", L10n.tr("diag.codec.invalidAppRulesMode"))
            }
        }
        if let rawRules = root["appRules"] {
            if let list = rawRules as? [Any] {
                var parsedRules: [AppLayerRule] = []
                for (idx, item) in list.enumerated() {
                    let rPath = "appRules[\(idx)]"
                    guard let obj = item as? [String: Any] else {
                        ctx.error(rPath, L10n.tr("diag.codec.mustBeObject"))
                        continue
                    }
                    guard let rawBundles = obj["bundleIDs"] as? [Any] else {
                        ctx.error("\(rPath).bundleIDs", L10n.tr("diag.codec.mustBeStringArray"))
                        continue
                    }
                    var bundleIDs: [String] = []
                    for (bIdx, bItem) in rawBundles.enumerated() {
                        if let s = bItem as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            bundleIDs.append(s)
                        } else {
                            ctx.error("\(rPath).bundleIDs[\(bIdx)]", L10n.tr("diag.codec.mustBeNonEmptyString"))
                        }
                    }
                    guard let layerStr = obj["layer"] as? String, !layerStr.isEmpty else {
                        ctx.error("\(rPath).layer", L10n.tr("diag.codec.mustBeNonEmptyLayerID"))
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
                ctx.error("appRules", L10n.tr("diag.codec.mustBeArray"))
            }
        }

        // 10. toolFallbackKeys
        if let rawFallbacks = root["toolFallbackKeys"] {
            if let dict = rawFallbacks as? [String: Any] {
                for toolRaw in dict.keys.sorted() {
                    let fPath = "toolFallbackKeys.\(toolRaw)"
                    guard let keyList = dict[toolRaw] as? [Any] else {
                        ctx.error(fPath, L10n.tr("diag.codec.mustBeKeyIDArray"))
                        continue
                    }
                    var keySet = Set<KeyID>()
                    for (kIdx, item) in keyList.enumerated() {
                        if let s = item as? String, !s.isEmpty {
                            keySet.insert(KeyID(s))
                        } else {
                            ctx.error("\(fPath)[\(kIdx)]", L10n.tr("diag.codec.mustBeNonEmptyKeyName"))
                        }
                    }
                    profile.toolFallbackKeys[ToolID(toolRaw)] = keySet
                }
            } else {
                ctx.error("toolFallbackKeys", L10n.tr("diag.codec.mustBeObject"))
            }
        }

        // 11. hud (floating status pill placement)
        if let rawHUD = root["hud"] {
            if let dict = rawHUD as? [String: Any] {
                applyHUDOverlay(dict, into: &profile.hud, ctx: &ctx)
            } else {
                ctx.error("hud", L10n.tr("diag.codec.mustBeObject"))
            }
        }

        // 12. voice (static session timing only)
        if let rawVoice = root["voice"] {
            if let dict = rawVoice as? [String: Any] {
                applyVoiceTimingOverlay(dict, into: &profile.voiceTiming, ctx: &ctx)
            } else {
                ctx.error("voice", L10n.tr("diag.codec.mustBeObject"))
            }
        }

        // 13. tools (gridPointer / virtualKeyboard basic parameters)
        if let rawTools = root["tools"] {
            if let dict = rawTools as? [String: Any] {
                for toolKey in dict.keys.sorted() {
                    switch toolKey {
                    case "gridPointer":
                        if let gpDict = dict[toolKey] as? [String: Any] {
                            applyGridPointerOverlay(gpDict, into: &profile.gridPointer, ctx: &ctx)
                        } else {
                            ctx.error("tools.gridPointer", L10n.tr("diag.codec.mustBeObject"))
                        }
                    case "virtualKeyboard":
                        if let vkDict = dict[toolKey] as? [String: Any] {
                            applyVirtualKeyboardOverlay(vkDict, into: &profile.virtualKeyboard, ctx: &ctx)
                        } else {
                            ctx.error("tools.virtualKeyboard", L10n.tr("diag.codec.mustBeObject"))
                        }
                    case "toolPalette":
                        if let tpDict = dict[toolKey] as? [String: Any] {
                            applyToolPaletteOverlay(tpDict, into: &profile.toolPalette, ctx: &ctx)
                        } else {
                            ctx.error("tools.toolPalette", L10n.tr("diag.codec.mustBeObject"))
                        }
                    case "appSwitcher":
                        if let asDict = dict[toolKey] as? [String: Any] {
                            applyAppSwitcherOverlay(asDict, into: &profile.appSwitcher, ctx: &ctx)
                        } else {
                            ctx.error("tools.appSwitcher", L10n.tr("diag.codec.mustBeObject"))
                        }
                    default:
                        ctx.warning("tools.\(toolKey)", L10n.tr("diag.codec.unknownToolConfig", toolKey))
                    }
                }
            } else {
                ctx.error("tools", L10n.tr("diag.codec.mustBeObject"))
            }
        }

        return profile
    }

    // MARK: - Section Overlays

    private static func applyHUDOverlay(_ dict: [String: Any], into hud: inout HUDConfig, ctx: inout ParseContext) {
        for k in dict.keys.sorted() where k != "pillPosition" {
            ctx.warning("hud.\(k)", L10n.tr("diag.codec.unknownField", k))
        }
        if let rawPos = dict["pillPosition"] {
            if let str = rawPos as? String, let pos = HUDPillPosition(rawValue: str) {
                hud.pillPosition = pos
            } else {
                ctx.error("hud.pillPosition", L10n.tr("diag.codec.invalidPillPosition"))
            }
        }
    }

    private static func applyTimingOverlay(_ dict: [String: Any], into timing: inout TimingConfig, ctx: inout ParseContext) {
        let allowed: Set<String> = [
            "holdMs", "doubleTapWindowMs", "repeatDelayMs", "repeatIntervalMs",
            "transientTimeoutMs", "prefixHintDelayMs", "overlayIdleTimeoutMs",
        ]
        for k in dict.keys.sorted() where !allowed.contains(k) {
            ctx.warning("timing.\(k)", L10n.tr("diag.codec.unknownField", k))
        }
        if let v = dict["holdMs"] {
            if let n = asInt(v) { timing.holdMs = n } else { ctx.error("timing.holdMs", L10n.tr("diag.codec.mustBeInt")) }
        }
        if let v = dict["doubleTapWindowMs"] {
            if let n = asInt(v) { timing.doubleTapWindowMs = n } else { ctx.error("timing.doubleTapWindowMs", L10n.tr("diag.codec.mustBeInt")) }
        }
        if let v = dict["repeatDelayMs"] {
            if let n = asInt(v) { timing.repeatDelayMs = n } else { ctx.error("timing.repeatDelayMs", L10n.tr("diag.codec.mustBeInt")) }
        }
        if let v = dict["repeatIntervalMs"] {
            if let n = asInt(v) { timing.repeatIntervalMs = n } else { ctx.error("timing.repeatIntervalMs", L10n.tr("diag.codec.mustBeInt")) }
        }
        if let v = dict["transientTimeoutMs"] {
            if let n = asInt(v) { timing.transientTimeoutMs = n } else { ctx.error("timing.transientTimeoutMs", L10n.tr("diag.codec.mustBeInt")) }
        }
        if let v = dict["prefixHintDelayMs"] {
            if let n = asInt(v) { timing.prefixHintDelayMs = n } else { ctx.error("timing.prefixHintDelayMs", L10n.tr("diag.codec.mustBeInt")) }
        }
        if let v = dict["overlayIdleTimeoutMs"] {
            if let n = asInt(v) { timing.overlayIdleTimeoutMs = n } else { ctx.error("timing.overlayIdleTimeoutMs", L10n.tr("diag.codec.mustBeInt")) }
        }
    }

    private static func applyMotionOverlay(_ dict: [String: Any], into motion: inout MotionConfig, ctx: inout ParseContext) {
        for k in dict.keys.sorted() where k != "pointer" && k != "scroll" {
            ctx.warning("motion.\(k)", L10n.tr("diag.codec.unknownField", k))
        }
        if let rawPointer = dict["pointer"] {
            if let pDict = rawPointer as? [String: Any] {
                applyPointerProfileOverlay(pDict, into: &motion.pointer, path: "motion.pointer", ctx: &ctx)
            } else {
                ctx.error("motion.pointer", L10n.tr("diag.codec.mustBeObject"))
            }
        }
        if let rawScroll = dict["scroll"] {
            if let sDict = rawScroll as? [String: Any] {
                applyScrollProfileOverlay(sDict, into: &motion.scroll, path: "motion.scroll", ctx: &ctx)
            } else {
                ctx.error("motion.scroll", L10n.tr("diag.codec.mustBeObject"))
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
            ctx.warning("\(path).\(k)", L10n.tr("diag.codec.unknownField", k))
        }
        if let v = dict["initialNudgePt"] {
            if let d = asDouble(v) { profile.initialNudgePt = d } else { ctx.error("\(path).initialNudgePt", L10n.tr("diag.codec.mustBeNumber")) }
        }
        if let v = dict["startSpeedPtPerSec"] {
            if let d = asDouble(v) { profile.startSpeedPtPerSec = d } else { ctx.error("\(path).startSpeedPtPerSec", L10n.tr("diag.codec.mustBeNumber")) }
        }
        if let v = dict["maxSpeedPtPerSec"] {
            if let d = asDouble(v) { profile.maxSpeedPtPerSec = d } else { ctx.error("\(path).maxSpeedPtPerSec", L10n.tr("diag.codec.mustBeNumber")) }
        }
        if let v = dict["rampDurationSec"] {
            if let d = asDouble(v) { profile.rampDurationSec = d } else { ctx.error("\(path).rampDurationSec", L10n.tr("diag.codec.mustBeNumber")) }
        }
        if let v = dict["accelerationExponent"] {
            if let d = asDouble(v) { profile.accelerationExponent = d } else { ctx.error("\(path).accelerationExponent", L10n.tr("diag.codec.mustBeNumber")) }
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
            ctx.warning("\(path).\(k)", L10n.tr("diag.codec.unknownField", k))
        }
        if let v = dict["initialNudgePx"] {
            if let d = asDouble(v) { profile.initialNudgePx = d } else { ctx.error("\(path).initialNudgePx", L10n.tr("diag.codec.mustBeNumber")) }
        }
        if let v = dict["startSpeedPxPerSec"] {
            if let d = asDouble(v) { profile.startSpeedPxPerSec = d } else { ctx.error("\(path).startSpeedPxPerSec", L10n.tr("diag.codec.mustBeNumber")) }
        }
        if let v = dict["maxSpeedPxPerSec"] {
            if let d = asDouble(v) { profile.maxSpeedPxPerSec = d } else { ctx.error("\(path).maxSpeedPxPerSec", L10n.tr("diag.codec.mustBeNumber")) }
        }
        if let v = dict["rampDurationSec"] {
            if let d = asDouble(v) { profile.rampDurationSec = d } else { ctx.error("\(path).rampDurationSec", L10n.tr("diag.codec.mustBeNumber")) }
        }
        if let v = dict["accelerationExponent"] {
            if let d = asDouble(v) { profile.accelerationExponent = d } else { ctx.error("\(path).accelerationExponent", L10n.tr("diag.codec.mustBeNumber")) }
        }
        if let v = dict["invertDirection"] {
            if let b = asBool(v) { profile.invertDirection = b } else { ctx.error("\(path).invertDirection", L10n.tr("diag.codec.mustBeBool")) }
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
            ctx.warning("voice.\(k)", L10n.tr("diag.codec.unknownVoiceField", k))
        }
        if let v = dict["fallbackToSystemWhenUnavailable"] {
            if let b = asBool(v) { voice.fallbackToSystemWhenUnavailable = b } else { ctx.error("voice.fallbackToSystemWhenUnavailable", L10n.tr("diag.codec.mustBeBool")) }
        }
        if let v = dict["commitGraceMs"] {
            if let n = asInt(v) { voice.commitGraceMs = n } else { ctx.error("voice.commitGraceMs", L10n.tr("diag.codec.mustBeInt")) }
        }
        if let v = dict["drainTimeoutMs"] {
            if let n = asInt(v) { voice.drainTimeoutMs = n } else { ctx.error("voice.drainTimeoutMs", L10n.tr("diag.codec.mustBeInt")) }
        }
        if let v = dict["preRollMaxMs"] {
            if let n = asInt(v) { voice.preRollMaxMs = n } else { ctx.error("voice.preRollMaxMs", L10n.tr("diag.codec.mustBeInt")) }
        }
    }

    private static func parseOptionalIdentityString(
        _ dict: [String: Any],
        key: String,
        path: String,
        into target: inout String?,
        ctx: inout ParseContext
    ) {
        guard let raw = dict[key] else { return }
        if raw is NSNull {
            target = nil
        } else if let s = raw as? String {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            target = trimmed.isEmpty ? nil : trimmed
        } else {
            ctx.error("\(path).\(key)", L10n.tr("diag.codec.mustBeStringOrNull"))
        }
    }

    private static func applyGridPointerOverlay(
        _ dict: [String: Any],
        into grid: inout GridPointerConfig,
        ctx: inout ParseContext
    ) {
        let allowed: Set<String> = [
            "name", "icon",
            "previewGroups", "actionCycle", "showGrid", "showDiagonals",
            "directClickKey", "directClickHoldCancelMs", "undoKey", "cancelKey",
            "switchActionKey", "nextActionAltKey", "prevActionAltKey", "nextMonitorKey",
            "levels",
        ]
        for k in dict.keys.sorted() where !allowed.contains(k) {
            ctx.warning("tools.gridPointer.\(k)", L10n.tr("diag.codec.unknownField", k))
        }
        parseOptionalIdentityString(dict, key: "name", path: "tools.gridPointer", into: &grid.name, ctx: &ctx)
        parseOptionalIdentityString(dict, key: "icon", path: "tools.gridPointer", into: &grid.icon, ctx: &ctx)
        if let rawLevels = dict["levels"] {
            if let arr = rawLevels as? [Any] {
                var parsedLevels: [GridLevelSpec] = []
                for (i, item) in arr.enumerated() {
                    if let level = parseGridLevelSpec(item, path: "tools.gridPointer.levels[\(i)]", ctx: &ctx) {
                        parsedLevels.append(level)
                    }
                }
                grid.levels = parsedLevels
            } else {
                ctx.error("tools.gridPointer.levels", L10n.tr("diag.codec.mustBeGridLevelsArray"))
            }
        }
        if let v = dict["previewGroups"] {
            if let arr = v as? [Any] {
                var parsed: [Int] = []
                for (i, item) in arr.enumerated() {
                    if let n = asInt(item), n > 0 {
                        parsed.append(n)
                    } else {
                        ctx.error("tools.gridPointer.previewGroups[\(i)]", L10n.tr("diag.codec.mustBePositiveInt"))
                    }
                }
                grid.previewGroups = parsed
            } else {
                ctx.error("tools.gridPointer.previewGroups", L10n.tr("diag.codec.mustBePositiveIntArray"))
            }
        }
        if let v = dict["actionCycle"] {
            if let arr = v as? [Any] {
                var parsed: [GridClickAction] = []
                for (i, item) in arr.enumerated() {
                    if let str = item as? String, let act = GridClickAction(rawValue: str) {
                        parsed.append(act)
                    } else {
                        ctx.error("tools.gridPointer.actionCycle[\(i)]", L10n.tr("diag.codec.invalidGridAction"))
                    }
                }
                grid.actionCycle = parsed
            } else {
                ctx.error("tools.gridPointer.actionCycle", L10n.tr("diag.codec.mustBeStringArray"))
            }
        }
        if let v = dict["showGrid"] {
            if let b = asBool(v) { grid.showGrid = b } else { ctx.error("tools.gridPointer.showGrid", L10n.tr("diag.codec.mustBeBool")) }
        }
        if let v = dict["showDiagonals"] {
            if let b = asBool(v) { grid.showDiagonals = b } else { ctx.error("tools.gridPointer.showDiagonals", L10n.tr("diag.codec.mustBeBool")) }
        }
        if let v = dict["directClickKey"] {
            if let s = v as? String, !s.isEmpty { grid.directClickKey = KeyID(s) } else { ctx.error("tools.gridPointer.directClickKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["directClickHoldCancelMs"] {
            if let n = asInt(v) { grid.directClickHoldCancelMs = n } else { ctx.error("tools.gridPointer.directClickHoldCancelMs", L10n.tr("diag.codec.mustBeInt")) }
        }
        if let v = dict["undoKey"] {
            if let s = v as? String, !s.isEmpty { grid.undoKey = KeyID(s) } else { ctx.error("tools.gridPointer.undoKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["cancelKey"] {
            if v is NSNull {
                grid.cancelKey = nil
            } else if let s = v as? String, !s.isEmpty {
                grid.cancelKey = KeyID(s)
            } else {
                ctx.error("tools.gridPointer.cancelKey", L10n.tr("diag.codec.mustBeNonEmptyKeyOrNull"))
            }
        }
        if let v = dict["switchActionKey"] {
            if let s = v as? String, !s.isEmpty { grid.switchActionKey = KeyID(s) } else { ctx.error("tools.gridPointer.switchActionKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["nextActionAltKey"] {
            if v is NSNull {
                grid.nextActionAltKey = nil
            } else if let s = v as? String, !s.isEmpty {
                grid.nextActionAltKey = KeyID(s)
            } else {
                ctx.error("tools.gridPointer.nextActionAltKey", L10n.tr("diag.codec.mustBeNonEmptyKeyOrNull"))
            }
        }
        if let v = dict["prevActionAltKey"] {
            if v is NSNull {
                grid.prevActionAltKey = nil
            } else if let s = v as? String, !s.isEmpty {
                grid.prevActionAltKey = KeyID(s)
            } else {
                ctx.error("tools.gridPointer.prevActionAltKey", L10n.tr("diag.codec.mustBeNonEmptyKeyOrNull"))
            }
        }
        if let v = dict["nextMonitorKey"] {
            if let s = v as? String, !s.isEmpty { grid.nextMonitorKey = KeyID(s) } else { ctx.error("tools.gridPointer.nextMonitorKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
    }

    private static func applyVirtualKeyboardOverlay(
        _ dict: [String: Any],
        into vk: inout VirtualKeyboardConfig,
        ctx: inout ParseContext
    ) {
        let allowed: Set<String> = [
            "name", "icon",
            "initialDockPosition", "initialRow", "initialCol",
            "directionHoldJumpMs", "okRepeatDelayMs", "okRepeatIntervalMs", "physicalHoldMs", "closeHoldDockMs",
            "closeKey", "confirmKey", "backspaceKey", "spaceKey", "returnKey", "prevPageKey", "nextPageKey",
            "backHoldModifier", "homeHoldModifier", "prevPageHoldModifier", "nextPageHoldModifier",
            "pageOrder", "pages",
        ]
        for k in dict.keys.sorted() where !allowed.contains(k) {
            ctx.warning("tools.virtualKeyboard.\(k)", L10n.tr("diag.codec.unknownField", k))
        }
        parseOptionalIdentityString(dict, key: "name", path: "tools.virtualKeyboard", into: &vk.name, ctx: &ctx)
        parseOptionalIdentityString(dict, key: "icon", path: "tools.virtualKeyboard", into: &vk.icon, ctx: &ctx)
        if let rawPages = dict["pages"] {
            applyVirtualKeyboardPagesOverlay(rawPages, into: &vk.pages, ctx: &ctx)
        }
        if let rawPageOrder = dict["pageOrder"] {
            applyVirtualKeyboardPageOrder(rawPageOrder, into: &vk.pages, ctx: &ctx)
        }
        if let v = dict["initialDockPosition"] {
            if let s = v as? String, let pos = VirtualKeyboardDockPosition(rawValue: s) {
                vk.initialDockPosition = pos
            } else {
                ctx.error("tools.virtualKeyboard.initialDockPosition", L10n.tr("diag.codec.invalidDockPosition"))
            }
        }
        if let v = dict["initialRow"] {
            if let n = asInt(v) { vk.initialRow = n } else { ctx.error("tools.virtualKeyboard.initialRow", L10n.tr("diag.codec.mustBeInt")) }
        }
        if let v = dict["initialCol"] {
            if let n = asInt(v) { vk.initialCol = n } else { ctx.error("tools.virtualKeyboard.initialCol", L10n.tr("diag.codec.mustBeInt")) }
        }
        if let v = dict["directionHoldJumpMs"] {
            if let n = asInt(v), n >= 1 { vk.directionHoldJumpMs = n } else { ctx.error("tools.virtualKeyboard.directionHoldJumpMs", L10n.tr("diag.codec.mustBePositiveInt")) }
        }
        if let v = dict["okRepeatDelayMs"] {
            if let n = asInt(v), n >= 1 { vk.okRepeatDelayMs = n } else { ctx.error("tools.virtualKeyboard.okRepeatDelayMs", L10n.tr("diag.codec.mustBePositiveInt")) }
        }
        if let v = dict["okRepeatIntervalMs"] {
            if let n = asInt(v), n >= 1 { vk.okRepeatIntervalMs = n } else { ctx.error("tools.virtualKeyboard.okRepeatIntervalMs", L10n.tr("diag.codec.mustBePositiveInt")) }
        }
        if let v = dict["physicalHoldMs"] {
            if let n = asInt(v), n >= 1 { vk.physicalHoldMs = n } else { ctx.error("tools.virtualKeyboard.physicalHoldMs", L10n.tr("diag.codec.mustBePositiveInt")) }
        }
        if let v = dict["closeHoldDockMs"] {
            if let n = asInt(v), n >= 1 { vk.closeHoldDockMs = n } else { ctx.error("tools.virtualKeyboard.closeHoldDockMs", L10n.tr("diag.codec.mustBePositiveInt")) }
        }
        if let v = dict["closeKey"] {
            if let s = v as? String, !s.isEmpty { vk.closeKey = KeyID(s) } else { ctx.error("tools.virtualKeyboard.closeKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["confirmKey"] {
            if let s = v as? String, !s.isEmpty { vk.confirmKey = KeyID(s) } else { ctx.error("tools.virtualKeyboard.confirmKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["backspaceKey"] {
            if let s = v as? String, !s.isEmpty { vk.backspaceKey = KeyID(s) } else { ctx.error("tools.virtualKeyboard.backspaceKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["spaceKey"] {
            if let s = v as? String, !s.isEmpty { vk.spaceKey = KeyID(s) } else { ctx.error("tools.virtualKeyboard.spaceKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["returnKey"] {
            if let s = v as? String, !s.isEmpty { vk.returnKey = KeyID(s) } else { ctx.error("tools.virtualKeyboard.returnKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["prevPageKey"] {
            if let s = v as? String, !s.isEmpty { vk.prevPageKey = KeyID(s) } else { ctx.error("tools.virtualKeyboard.prevPageKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["nextPageKey"] {
            if let s = v as? String, !s.isEmpty { vk.nextPageKey = KeyID(s) } else { ctx.error("tools.virtualKeyboard.nextPageKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["backHoldModifier"] {
            if let s = v as? String, let m = KeyChordDSL.parseModifier(s) {
                vk.backHoldModifier = m
            } else {
                ctx.error("tools.virtualKeyboard.backHoldModifier", L10n.tr("diag.codec.invalidModifierName"))
            }
        }
        if let v = dict["homeHoldModifier"] {
            if let s = v as? String, let m = KeyChordDSL.parseModifier(s) {
                vk.homeHoldModifier = m
            } else {
                ctx.error("tools.virtualKeyboard.homeHoldModifier", L10n.tr("diag.codec.invalidModifierName"))
            }
        }
        if let v = dict["prevPageHoldModifier"] {
            if let s = v as? String, let m = KeyChordDSL.parseModifier(s) {
                vk.prevPageHoldModifier = m
            } else {
                ctx.error("tools.virtualKeyboard.prevPageHoldModifier", L10n.tr("diag.codec.invalidModifierName"))
            }
        }
        if let v = dict["nextPageHoldModifier"] {
            if let s = v as? String, let m = KeyChordDSL.parseModifier(s) {
                vk.nextPageHoldModifier = m
            } else {
                ctx.error("tools.virtualKeyboard.nextPageHoldModifier", L10n.tr("diag.codec.invalidModifierName"))
            }
        }
    }

    private static func applyToolPaletteOverlay(
        _ dict: [String: Any],
        into tp: inout ToolPaletteConfig,
        ctx: inout ParseContext
    ) {
        let allowed: Set<String> = [
            "name", "icon",
            "pageOrder", "pages", "rememberLastSelection",
            "confirmKey", "keepOpenTriggerKey", "closeKey", "altCloseKey",
            "prevPageKey", "nextPageKey", "nextMonitorKey",
            "repeatDelayMs", "repeatIntervalMs",
        ]
        for k in dict.keys.sorted() where !allowed.contains(k) {
            ctx.warning("tools.toolPalette.\(k)", L10n.tr("diag.codec.unknownField", k))
        }
        parseOptionalIdentityString(dict, key: "name", path: "tools.toolPalette", into: &tp.name, ctx: &ctx)
        parseOptionalIdentityString(dict, key: "icon", path: "tools.toolPalette", into: &tp.icon, ctx: &ctx)
        if let rawPages = dict["pages"] {
            applyToolPalettePagesOverlay(rawPages, into: &tp.pages, ctx: &ctx)
        }
        if let rawOrder = dict["pageOrder"] {
            applyToolPalettePageOrder(rawOrder, into: &tp.pages, ctx: &ctx)
        }
        if let v = dict["rememberLastSelection"] {
            if let b = asBool(v) { tp.rememberLastSelection = b } else { ctx.error("tools.toolPalette.rememberLastSelection", L10n.tr("diag.codec.mustBeBool")) }
        }
        if let v = dict["confirmKey"] {
            if let s = v as? String, !s.isEmpty { tp.confirmKey = KeyID(s) } else { ctx.error("tools.toolPalette.confirmKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["keepOpenTriggerKey"] {
            if v is NSNull {
                tp.keepOpenTriggerKey = nil
            } else if let s = v as? String, !s.isEmpty {
                tp.keepOpenTriggerKey = KeyID(s)
            } else {
                ctx.error("tools.toolPalette.keepOpenTriggerKey", L10n.tr("diag.codec.mustBeNonEmptyKeyOrNull"))
            }
        }
        if let v = dict["closeKey"] {
            if let s = v as? String, !s.isEmpty { tp.closeKey = KeyID(s) } else { ctx.error("tools.toolPalette.closeKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["altCloseKey"] {
            if v is NSNull {
                tp.altCloseKey = nil
            } else if let s = v as? String, !s.isEmpty {
                tp.altCloseKey = KeyID(s)
            } else {
                ctx.error("tools.toolPalette.altCloseKey", L10n.tr("diag.codec.mustBeNonEmptyKeyOrNull"))
            }
        }
        if let v = dict["prevPageKey"] {
            if let s = v as? String, !s.isEmpty { tp.prevPageKey = KeyID(s) } else { ctx.error("tools.toolPalette.prevPageKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["nextPageKey"] {
            if let s = v as? String, !s.isEmpty { tp.nextPageKey = KeyID(s) } else { ctx.error("tools.toolPalette.nextPageKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["nextMonitorKey"] {
            if let s = v as? String, !s.isEmpty { tp.nextMonitorKey = KeyID(s) } else { ctx.error("tools.toolPalette.nextMonitorKey", L10n.tr("diag.codec.mustBeNonEmptyKeyName")) }
        }
        if let v = dict["repeatDelayMs"] {
            if let n = asInt(v), n >= 1 { tp.repeatDelayMs = n } else { ctx.error("tools.toolPalette.repeatDelayMs", L10n.tr("diag.codec.mustBePositiveInt")) }
        }
        if let v = dict["repeatIntervalMs"] {
            if let n = asInt(v), n >= 1 { tp.repeatIntervalMs = n } else { ctx.error("tools.toolPalette.repeatIntervalMs", L10n.tr("diag.codec.mustBePositiveInt")) }
        }
    }

    private static func applyAppSwitcherOverlay(
        _ dict: [String: Any],
        into sw: inout AppSwitcherConfig,
        ctx: inout ParseContext
    ) {
        let allowed: Set<String> = ["name", "icon", "repeatDelayMs", "repeatIntervalMs"]
        for k in dict.keys.sorted() where !allowed.contains(k) {
            ctx.warning("tools.appSwitcher.\(k)", L10n.tr("diag.codec.unknownField", k))
        }
        parseOptionalIdentityString(dict, key: "name", path: "tools.appSwitcher", into: &sw.name, ctx: &ctx)
        parseOptionalIdentityString(dict, key: "icon", path: "tools.appSwitcher", into: &sw.icon, ctx: &ctx)
        if let v = dict["repeatDelayMs"] {
            if let n = asInt(v), n >= 1 { sw.repeatDelayMs = n } else { ctx.error("tools.appSwitcher.repeatDelayMs", L10n.tr("diag.codec.mustBePositiveInt")) }
        }
        if let v = dict["repeatIntervalMs"] {
            if let n = asInt(v), n >= 1 { sw.repeatIntervalMs = n } else { ctx.error("tools.appSwitcher.repeatIntervalMs", L10n.tr("diag.codec.mustBePositiveInt")) }
        }
    }

    private static func applyToolPalettePagesOverlay(
        _ raw: Any,
        into pages: inout [ToolPalettePageSpec],
        ctx: inout ParseContext
    ) {
        if let arr = raw as? [Any] {
            var replaced: [ToolPalettePageSpec] = []
            for (idx, item) in arr.enumerated() {
                let pPath = "tools.toolPalette.pages[\(idx)]"
                guard let obj = item as? [String: Any] else {
                    ctx.error(pPath, L10n.tr("diag.codec.pageMustBeObject"))
                    continue
                }
                guard let id = obj["id"] as? String, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    ctx.error("\(pPath).id", L10n.tr("diag.codec.pageNeedsID"))
                    continue
                }
                if let parsed = parseToolPalettePage(id: id, dict: obj, existing: nil, path: pPath, ctx: &ctx) {
                    replaced.append(parsed)
                }
            }
            pages = replaced
            return
        }

        guard let map = raw as? [String: Any] else {
            ctx.error("tools.toolPalette.pages", L10n.tr("diag.codec.pagesMustBeMapOrArray"))
            return
        }

        for pageID in map.keys.sorted() {
            let pPath = "tools.toolPalette.pages.\(pageID)"
            let val = map[pageID]
            if val is NSNull {
                pages.removeAll { $0.id == pageID }
                continue
            }
            guard let obj = val as? [String: Any] else {
                ctx.error(pPath, L10n.tr("diag.codec.pageMustBeObjectOrNull"))
                continue
            }
            let existingIdx = pages.firstIndex { $0.id == pageID }
            let existing = existingIdx.map { pages[$0] }
            if let merged = parseToolPalettePage(id: pageID, dict: obj, existing: existing, path: pPath, ctx: &ctx) {
                if let idx = existingIdx {
                    pages[idx] = merged
                } else {
                    pages.append(merged)
                }
            }
        }
    }

    private static func applyToolPalettePageOrder(
        _ raw: Any,
        into pages: inout [ToolPalettePageSpec],
        ctx: inout ParseContext
    ) {
        guard let arr = raw as? [Any] else {
            ctx.error("tools.toolPalette.pageOrder", L10n.tr("diag.codec.pageOrderMustBeStringArray"))
            return
        }
        let byID = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) })
        var ordered: [ToolPalettePageSpec] = []
        var seen = Set<String>()
        for (idx, item) in arr.enumerated() {
            guard let id = item as? String, !id.isEmpty else {
                ctx.error("tools.toolPalette.pageOrder[\(idx)]", L10n.tr("diag.codec.pageIDNonEmpty"))
                continue
            }
            guard let page = byID[id] else {
                ctx.error("tools.toolPalette.pageOrder[\(idx)]", L10n.tr("diag.codec.pageNotFound", id))
                continue
            }
            if seen.insert(id).inserted {
                ordered.append(page)
            }
        }
        pages = ordered
    }

    private static func parseToolPalettePage(
        id: String,
        dict: [String: Any],
        existing: ToolPalettePageSpec?,
        path: String,
        ctx: inout ParseContext
    ) -> ToolPalettePageSpec? {
        let allowed: Set<String> = ["id", "name", "columns", "items"]
        for k in dict.keys.sorted() where !allowed.contains(k) {
            ctx.warning("\(path).\(k)", L10n.tr("diag.codec.unknownField", k))
        }

        var name = existing?.name ?? id
        if let rawName = dict["name"] {
            if let s = rawName as? String {
                name = s
            } else {
                ctx.error("\(path).name", L10n.tr("diag.codec.mustBeString"))
            }
        }

        var columns = existing?.columns ?? 3
        if let rawCols = dict["columns"] {
            if let n = asInt(rawCols), n >= 1 && n <= 5 {
                columns = n
            } else {
                ctx.error("\(path).columns", L10n.tr("diag.codec.paletteColsRange"))
            }
        }

        var items = existing?.items ?? []
        if let rawItems = dict["items"] {
            guard let arr = rawItems as? [Any] else {
                ctx.error("\(path).items", L10n.tr("diag.codec.mustBeArray"))
                return nil
            }
            var parsedItems: [ToolPaletteItem] = []
            for (idx, itemRaw) in arr.enumerated() {
                if let parsed = parseToolPaletteItem(itemRaw, index: idx, path: "\(path).items[\(idx)]", ctx: &ctx) {
                    parsedItems.append(parsed)
                }
            }
            items = parsedItems
        } else if existing == nil {
            ctx.error("\(path).items", L10n.tr("diag.codec.paletteNewPageNeedsItems"))
            return nil
        }

        return ToolPalettePageSpec(id: id, name: name, columns: columns, items: items)
    }

    private static func parseToolPaletteItem(
        _ raw: Any,
        index: Int,
        path: String,
        ctx: inout ParseContext
    ) -> ToolPaletteItem? {
        guard let obj = raw as? [String: Any] else {
            ctx.error(path, L10n.tr("diag.codec.mustBeObject"))
            return nil
        }
        let allowed: Set<String> = ["id", "title", "subtitle", "symbolName", "action", "dismissAfterTrigger"]
        for k in obj.keys.sorted() where !allowed.contains(k) {
            ctx.warning("\(path).\(k)", L10n.tr("diag.codec.unknownField", k))
        }
        guard let rawAction = obj["action"],
              let action = parseAction(rawAction, path: "\(path).action", ctx: &ctx) else {
            if obj["action"] == nil {
                ctx.error("\(path).action", L10n.tr("diag.codec.paletteItemNeedsAction"))
            }
            return nil
        }

        let title: String
        if let rawTitle = obj["title"] {
            if let s = rawTitle as? String {
                title = s
            } else {
                ctx.error("\(path).title", L10n.tr("diag.codec.mustBeString"))
                return nil
            }
        } else {
            title = action.defaultHUDLabel
        }

        let id: String
        if let rawID = obj["id"], !(rawID is NSNull) {
            if let s = rawID as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                id = s
            } else {
                ctx.error("\(path).id", L10n.tr("diag.codec.mustBeNonEmptyString"))
                return nil
            }
        } else {
            id = "item_\(index + 1)"
        }

        var subtitle: String?
        if let rawSub = obj["subtitle"], !(rawSub is NSNull) {
            if let s = rawSub as? String { subtitle = s } else { ctx.error("\(path).subtitle", L10n.tr("diag.codec.mustBeString")) }
        }

        var symbolName: String?
        if let rawSym = obj["symbolName"], !(rawSym is NSNull) {
            if let s = rawSym as? String { symbolName = s } else { ctx.error("\(path).symbolName", L10n.tr("diag.codec.mustBeString")) }
        }

        var dismissAfterTrigger = true
        if let rawDismiss = obj["dismissAfterTrigger"], !(rawDismiss is NSNull) {
            if let b = asBool(rawDismiss) {
                dismissAfterTrigger = b
            } else {
                ctx.error("\(path).dismissAfterTrigger", L10n.tr("diag.codec.mustBeBool"))
            }
        }

        return ToolPaletteItem(
            id: id,
            title: title,
            subtitle: subtitle,
            symbolName: symbolName,
            action: action,
            dismissAfterTrigger: dismissAfterTrigger
        )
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
                ctx.error(keyPath, L10n.tr("diag.codec.bindingMustBeObjectOrNull"))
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
            ctx.warning("\(path).\(k)", L10n.tr("diag.codec.unknownBindingField", k))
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
                    if let n = asInt(h) { holdMs = n } else { ctx.error("\(path).timing.holdMs", L10n.tr("diag.codec.mustBeInt")) }
                }
                if let dt = tDict["doubleTapWindowMs"] {
                    if let n = asInt(dt) { doubleTapWindowMs = n } else { ctx.error("\(path).timing.doubleTapWindowMs", L10n.tr("diag.codec.mustBeInt")) }
                }
            } else {
                ctx.error("\(path).timing", L10n.tr("diag.codec.mustBeObject"))
            }
        }
        if let h = dict["holdMs"], !(h is NSNull) {
            if let n = asInt(h) { holdMs = n } else { ctx.error("\(path).holdMs", L10n.tr("diag.codec.mustBeInt")) }
        }
        if let dt = dict["doubleTapWindowMs"], !(dt is NSNull) {
            if let n = asInt(dt) { doubleTapWindowMs = n } else { ctx.error("\(path).doubleTapWindowMs", L10n.tr("diag.codec.mustBeInt")) }
        }

        let timing: TimingOverride? = (holdMs != nil || doubleTapWindowMs != nil)
            ? TimingOverride(holdMs: holdMs, doubleTapWindowMs: doubleTapWindowMs)
            : nil

        var label: String?
        if let rawLabel = dict["label"] ?? dict["hudLabel"], !(rawLabel is NSNull) {
            if let s = rawLabel as? String {
                label = s
            } else {
                ctx.error("\(path).label", L10n.tr("diag.codec.mustBeString"))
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
            ctx.error(path, L10n.tr("diag.codec.holdMustBeStringOrObject"))
            return nil
        }

        if let mode = obj["mode"] as? String {
            switch mode {
            case "trigger":
                guard let rawAction = obj["action"] else {
                    ctx.error("\(path).action", L10n.tr("diag.codec.triggerNeedsAction"))
                    return nil
                }
                guard let action = parseAction(rawAction, path: "\(path).action", ctx: &ctx) else { return nil }
                return .trigger(action)

            case "repeat":
                guard let rawAction = obj["action"] else {
                    ctx.error("\(path).action", L10n.tr("diag.codec.repeatNeedsAction"))
                    return nil
                }
                guard let action = parseAction(rawAction, path: "\(path).action", ctx: &ctx) else { return nil }
                var fireOnDown = true
                if let rawFOD = obj["fireOnDown"] {
                    if let b = asBool(rawFOD) { fireOnDown = b } else { ctx.error("\(path).fireOnDown", L10n.tr("diag.codec.mustBeBool")) }
                }
                var delayMs: Int?
                if let rawDelay = obj["delayMs"] {
                    if let n = asInt(rawDelay) { delayMs = n } else { ctx.error("\(path).delayMs", L10n.tr("diag.codec.mustBeInt")) }
                }
                var intervalMs: Int?
                if let rawInterval = obj["intervalMs"] {
                    if let n = asInt(rawInterval) { intervalMs = n } else { ctx.error("\(path).intervalMs", L10n.tr("diag.codec.mustBeInt")) }
                }
                return .repeat(action, fireOnDown: fireOnDown, delayMs: delayMs, intervalMs: intervalMs)

            case "continuous":
                guard let continuous = parseContinuousObject(obj, path: path, defaultMotion: defaultMotion, ctx: &ctx) else {
                    return nil
                }
                return .continuous(continuous)

            default:
                ctx.error("\(path).mode", L10n.tr("diag.codec.unknownHoldMode", mode))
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
                ctx.error(path, L10n.tr("diag.codec.invalidPointerDir", value))
                return nil
            }
            return .movePointer(dir, profile: defaultMotion.pointer)
        case "smoothScroll":
            guard let dir = ScrollDirection(rawValue: value) else {
                ctx.error(path, L10n.tr("diag.codec.invalidScrollDir", value))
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
            ctx.error("\(path).type", L10n.tr("diag.codec.continuousNeedsType"))
            return nil
        }
        switch typeStr {
        case "movePointer":
            guard let dirStr = obj["direction"] as? String, let dir = Direction2D(rawValue: dirStr) else {
                ctx.error("\(path).direction", L10n.tr("diag.codec.mustBeDirection"))
                return nil
            }
            var profile = defaultMotion.pointer
            if let rawProfile = obj["profile"] {
                if let pDict = rawProfile as? [String: Any] {
                    applyPointerProfileOverlay(pDict, into: &profile, path: "\(path).profile", ctx: &ctx)
                } else {
                    ctx.error("\(path).profile", L10n.tr("diag.codec.mustBeObject"))
                }
            }
            return .movePointer(dir, profile: profile)

        case "smoothScroll":
            guard let dirStr = obj["direction"] as? String, let dir = ScrollDirection(rawValue: dirStr) else {
                ctx.error("\(path).direction", L10n.tr("diag.codec.mustBeDirection"))
                return nil
            }
            var profile = defaultMotion.scroll
            if let rawProfile = obj["profile"] {
                if let sDict = rawProfile as? [String: Any] {
                    applyScrollProfileOverlay(sDict, into: &profile, path: "\(path).profile", ctx: &ctx)
                } else {
                    ctx.error("\(path).profile", L10n.tr("diag.codec.mustBeObject"))
                }
            }
            return .smoothScroll(dir, profile: profile)

        case "voicePushToTalk", "voicePTT":
            guard let chordStr = obj["chord"] as? String else {
                ctx.error("\(path).chord", L10n.tr("diag.codec.needsChordString"))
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
                ctx.error("\(path).chord", L10n.tr("diag.codec.needsChordString"))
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
            ctx.error("\(path).type", L10n.tr("diag.codec.unknownContinuousType", typeStr))
            return nil
        }
    }

    private static func parseAction(_ raw: Any, path: String, ctx: inout ParseContext) -> Action? {
        if let str = raw as? String {
            return parseActionShorthand(str, path: path, ctx: &ctx)
        }
        guard let obj = raw as? [String: Any] else {
            ctx.error(path, L10n.tr("diag.codec.actionMustBeStringOrObject"))
            return nil
        }
        guard let typeStr = obj["type"] as? String else {
            ctx.error("\(path).type", L10n.tr("diag.codec.actionNeedsType"))
            return nil
        }

        switch typeStr {
        case "key", "keyChord":
            guard let chordStr = obj["chord"] as? String else {
                ctx.error("\(path).chord", L10n.tr("diag.codec.keyNeedsChord"))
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
                ctx.error("\(path).button", L10n.tr("diag.codec.invalidMouseButton"))
                return nil
            }
            return .input(.mouseClick(btn))

        case "scroll", "scrollStep":
            guard let dirStr = obj["direction"] as? String, let dir = ScrollDirection(rawValue: dirStr) else {
                ctx.error("\(path).direction", L10n.tr("diag.codec.invalidDirectionField"))
                return nil
            }
            guard let pixels = asInt(obj["pixels"]) else {
                ctx.error("\(path).pixels", L10n.tr("diag.codec.pixelsMustBeInt"))
                return nil
            }
            return .input(.scrollStep(dir, pixels: pixels))

        case "media", "mediaKey":
            guard let keyStr = obj["key"] as? String, let media = MediaKey(rawValue: keyStr) else {
                ctx.error("\(path).key", L10n.tr("diag.codec.unknownMediaKey"))
                return nil
            }
            return .input(.mediaKey(media))

        case "os":
            guard let name = obj["name"] as? String else {
                ctx.error("\(path).name", L10n.tr("diag.codec.osNeedsName"))
                return nil
            }
            guard let osAct = parseSimpleOSAction(name) else {
                ctx.error("\(path).name", L10n.tr("diag.codec.unknownOSAction", name))
                return nil
            }
            return .os(osAct)

        case "voiceToggle":
            guard let chordStr = obj["chord"] as? String else {
                ctx.error("\(path).chord", L10n.tr("diag.codec.voiceToggleNeedsChord"))
                return nil
            }
            var tapCount = 1
            if let rawTapCount = obj["tapCount"] {
                if let n = asInt(rawTapCount) {
                    tapCount = n
                } else {
                    ctx.error("\(path).tapCount", L10n.tr("diag.codec.tapCountMustBeInt"))
                    return nil
                }
            }
            switch KeyChordDSL.parseChord(chordStr) {
            case .success(let chord): return .os(.voiceToggle(chord, tapCount: tapCount))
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
                    ctx.error("\(path).source", L10n.tr("diag.codec.invalidVoiceSource"))
                    return nil
                }
            }
            if let uid = obj["deviceUID"] as? String, !uid.isEmpty {
                let name = (obj["deviceName"] as? String) ?? uid
                return .os(.setVoiceMicSource(.audioDevice(uid: uid, name: name)))
            }
            ctx.error(path, L10n.tr("diag.codec.setVoiceMicNeedsField"))
            return nil

        case "activateApp":
            guard let bundleID = obj["bundleID"] as? String, !bundleID.isEmpty else {
                ctx.error("\(path).bundleID", L10n.tr("diag.codec.activateAppNeedsBundleID"))
                return nil
            }
            return .os(.activateApp(bundleID: bundleID))

        case "runCommand":
            guard let executable = obj["executable"] as? String, !executable.isEmpty else {
                ctx.error("\(path).executable", L10n.tr("diag.codec.runCommandNeedsExecutable"))
                return nil
            }
            var args: [String] = []
            if let rawArgs = obj["arguments"] {
                if let arr = rawArgs as? [Any] {
                    for (i, item) in arr.enumerated() {
                        if let s = item as? String {
                            args.append(s)
                        } else {
                            ctx.error("\(path).arguments[\(i)]", L10n.tr("diag.codec.argMustBeString"))
                        }
                    }
                } else {
                    ctx.error("\(path).arguments", L10n.tr("diag.codec.argsMustBeStringArray"))
                }
            }
            let label = obj["label"] as? String
            return .os(.runCommand(CommandSpec(executable: executable, arguments: args, label: label)))

        case "setLayer":
            guard let layer = obj["layer"] as? String, !layer.isEmpty else {
                ctx.error("\(path).layer", L10n.tr("diag.codec.setLayerNeedsLayer"))
                return nil
            }
            return .engine(.setLayer(LayerID(layer)))

        case "toggleLayer":
            guard let layer = obj["layer"] as? String, !layer.isEmpty else {
                ctx.error("\(path).layer", L10n.tr("diag.codec.toggleLayerNeedsLayer"))
                return nil
            }
            return .engine(.toggleLayer(LayerID(layer)))

        case "cycleLayer":
            let step = asInt(obj["step"]) ?? 1
            return .engine(.cycleLayer(step: step))

        case "resetLayer":
            return .engine(.resetLayer)

        case "pushTransient":
            guard let layer = obj["layer"] as? String, !layer.isEmpty else {
                ctx.error("\(path).layer", L10n.tr("diag.codec.pushTransientNeedsLayer"))
                return nil
            }
            let timeoutMs: Int?
            if let rawT = obj["timeoutMs"] {
                if let n = asInt(rawT) {
                    timeoutMs = n
                } else {
                    ctx.error("\(path).timeoutMs", L10n.tr("diag.codec.timeoutMustBeInt"))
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
                ctx.error("\(path).tool", L10n.tr("diag.codec.openToolNeedsTool"))
                return nil
            }
            return .engine(.openTool(ToolID(tool)))

        case "resetAll":
            return .engine(.resetAll)

        case "macro":
            guard let rawSteps = obj["steps"] as? [Any] else {
                ctx.error("\(path).steps", L10n.tr("diag.codec.macroNeedsSteps"))
                return nil
            }
            var defaultDelayMs = 16
            if let rawDelay = obj["defaultDelayMs"] {
                if let n = asInt(rawDelay) { defaultDelayMs = n } else { ctx.error("\(path).defaultDelayMs", L10n.tr("diag.codec.mustBeInt")) }
            }
            let label = obj["label"] as? String
            var steps: [MacroStep] = []
            for (idx, rawStep) in rawSteps.enumerated() {
                let sPath = "\(path).steps[\(idx)]"
                if let stepObj = rawStep as? [String: Any], let delayVal = stepObj["delayMs"] {
                    if let ms = asInt(delayVal) {
                        steps.append(.delay(ms: ms))
                    } else {
                        ctx.error("\(sPath).delayMs", L10n.tr("diag.codec.delayMustBeInt"))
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
                    ctx.error(sPath, L10n.tr("diag.codec.macroNoEngine"))
                case .macro:
                    ctx.error(sPath, L10n.tr("diag.codec.macroNoNesting"))
                }
            }
            return .macro(MacroAction(steps: steps, defaultDelayMs: defaultDelayMs, label: label))

        default:
            ctx.error("\(path).type", L10n.tr("diag.codec.unknownActionType", typeStr))
            return nil
        }
    }

    private static func parseActionShorthand(_ raw: String, path: String, ctx: inout ParseContext) -> Action? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed {
        case "overview", "toggleOverview": return .engine(.toggleOverview)
        case "resetLayer": return .engine(.resetLayer)
        case "popTransient": return .engine(.popTransient)
        case "resetAll": return .engine(.resetAll)
        default: break
        }

        guard let colonIdx = trimmed.firstIndex(of: ":") else {
            ctx.error(path, L10n.tr("diag.codec.invalidActionShorthand", trimmed))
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
                ctx.error(path, L10n.tr("diag.codec.invalidMouseShorthand", value))
                return nil
            }
            return .input(.mouseClick(btn))
        case "media":
            guard let media = MediaKey(rawValue: value) else {
                ctx.error(path, L10n.tr("diag.codec.invalidMediaShorthand", value))
                return nil
            }
            return .input(.mediaKey(media))
        case "os":
            guard let osAct = parseSimpleOSAction(value) else {
                ctx.error(path, L10n.tr("diag.codec.invalidOSShorthand", value))
                return nil
            }
            return .os(osAct)
        case "voiceToggle":
            let chordPart: String
            let tapCount: Int
            if let starIdx = value.lastIndex(of: "*") {
                chordPart = String(value[..<starIdx])
                let countPart = String(value[value.index(after: starIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard let parsedCount = Int(countPart) else {
                    ctx.error(path, L10n.tr("diag.codec.voiceToggleRepeatMustBeInt"))
                    return nil
                }
                tapCount = parsedCount
            } else {
                chordPart = value
                tapCount = 1
            }
            switch KeyChordDSL.parseChord(chordPart) {
            case .success(let chord): return .os(.voiceToggle(chord, tapCount: tapCount))
            case .failure(let err):
                ctx.error(path, err.message)
                return nil
            }
        case "setVoiceMic":
            switch value {
            case "systemDefault": return .os(.setVoiceMicSource(.systemDefault))
            case "remoteMic": return .os(.setVoiceMicSource(.remoteMic))
            default:
                ctx.error(path, L10n.tr("diag.codec.setVoiceMicShorthandOnly"))
                return nil
            }
        case "app":
            guard !value.isEmpty else {
                ctx.error(path, L10n.tr("diag.codec.appShorthandMissingID"))
                return nil
            }
            return .os(.activateApp(bundleID: value))
        case "layer":
            guard !value.isEmpty else {
                ctx.error(path, L10n.tr("diag.codec.layerShorthandMissingID"))
                return nil
            }
            return .engine(.setLayer(LayerID(value)))
        case "toggleLayer":
            guard !value.isEmpty else {
                ctx.error(path, L10n.tr("diag.codec.toggleLayerShorthandMissingID"))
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
                ctx.error(path, L10n.tr("diag.codec.cycleLayerShorthandInvalid"))
                return nil
            }
        case "transient":
            guard !value.isEmpty else {
                ctx.error(path, L10n.tr("diag.codec.transientShorthandMissingID"))
                return nil
            }
            return .engine(.pushTransient(LayerID(value), timeoutMs: nil))
        case "tool":
            guard !value.isEmpty else {
                ctx.error(path, L10n.tr("diag.codec.toolShorthandMissingID"))
                return nil
            }
            return .engine(.openTool(ToolID(value)))
        default:
            ctx.error(path, L10n.tr("diag.codec.unknownActionPrefix", prefix, trimmed))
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

    // MARK: - Export Encoders (Flat DSL, shared with ProfilePatchEncoder)

    internal static func encodeKeyBehavior(_ b: KeyBehavior, defaultMotion: MotionConfig) -> [String: Any] {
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

    internal static func encodeHoldAction(_ hold: HoldAction, defaultMotion: MotionConfig) -> Any {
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

    internal static func encodeAction(_ action: Action) -> Any {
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
            case .voiceToggle(let chord, let tapCount):
                let formatted = KeyChordDSL.formatChord(chord)
                return tapCount > 1 ? "voiceToggle:\(formatted)*\(tapCount)" : "voiceToggle:\(formatted)"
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
            case .resetLayer: return "resetLayer"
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

    internal static func encodePointerProfile(_ p: PointerSpeedProfile) -> [String: Any] {
        [
            "initialNudgePt": p.initialNudgePt,
            "startSpeedPtPerSec": p.startSpeedPtPerSec,
            "maxSpeedPtPerSec": p.maxSpeedPtPerSec,
            "rampDurationSec": p.rampDurationSec,
            "accelerationExponent": p.accelerationExponent,
        ]
    }

    internal static func encodeScrollProfile(_ s: ScrollSpeedProfile) -> [String: Any] {
        [
            "initialNudgePx": s.initialNudgePx,
            "startSpeedPxPerSec": s.startSpeedPxPerSec,
            "maxSpeedPxPerSec": s.maxSpeedPxPerSec,
            "rampDurationSec": s.rampDurationSec,
            "accelerationExponent": s.accelerationExponent,
            "invertDirection": s.invertDirection,
        ]
    }

    internal static func encodeGridPointerConfig(_ g: GridPointerConfig) -> [String: Any] {
        var obj: [String: Any] = [
            "levels": g.levels.map(encodeGridLevelSpec),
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
        if let name = g.name, !name.isEmpty { obj["name"] = name }
        if let icon = g.icon, !icon.isEmpty { obj["icon"] = icon }
        return obj
    }

    internal static func encodeVirtualKeyboardConfig(_ v: VirtualKeyboardConfig) -> [String: Any] {
        var obj: [String: Any] = [
            "pageOrder": v.pages.map(\.id),
            "pages": v.pages.map(encodeVirtualKeyboardPage),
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
        if let name = v.name, !name.isEmpty { obj["name"] = name }
        if let icon = v.icon, !icon.isEmpty { obj["icon"] = icon }
        return obj
    }

    internal static func encodeToolPaletteConfig(_ tp: ToolPaletteConfig) -> [String: Any] {
        var obj: [String: Any] = [
            "pageOrder": tp.pages.map(\.id),
            "pages": tp.pages.map(encodeToolPalettePage),
            "rememberLastSelection": tp.rememberLastSelection,
            "confirmKey": tp.confirmKey.rawValue,
            "keepOpenTriggerKey": tp.keepOpenTriggerKey?.rawValue ?? NSNull(),
            "closeKey": tp.closeKey.rawValue,
            "altCloseKey": tp.altCloseKey?.rawValue ?? NSNull(),
            "prevPageKey": tp.prevPageKey.rawValue,
            "nextPageKey": tp.nextPageKey.rawValue,
            "nextMonitorKey": tp.nextMonitorKey.rawValue,
            "repeatDelayMs": tp.repeatDelayMs,
            "repeatIntervalMs": tp.repeatIntervalMs,
        ]
        if let name = tp.name, !name.isEmpty { obj["name"] = name }
        if let icon = tp.icon, !icon.isEmpty { obj["icon"] = icon }
        return obj
    }

    internal static func encodeAppSwitcherConfig(_ sw: AppSwitcherConfig) -> [String: Any] {
        var obj: [String: Any] = [
            "repeatDelayMs": sw.repeatDelayMs,
            "repeatIntervalMs": sw.repeatIntervalMs,
        ]
        if let name = sw.name, !name.isEmpty { obj["name"] = name }
        if let icon = sw.icon, !icon.isEmpty { obj["icon"] = icon }
        return obj
    }

    internal static func encodeToolPalettePage(_ page: ToolPalettePageSpec) -> [String: Any] {
        [
            "id": page.id,
            "name": page.name,
            "columns": page.columns,
            "items": page.items.map(encodeToolPaletteItem),
        ]
    }

    internal static func encodeToolPaletteItem(_ item: ToolPaletteItem) -> [String: Any] {
        var obj: [String: Any] = [
            "id": item.id,
            "title": item.title,
            "action": encodeAction(item.action),
        ]
        if let sub = item.subtitle, !sub.isEmpty {
            obj["subtitle"] = sub
        }
        if let sym = item.symbolName, !sym.isEmpty {
            obj["symbolName"] = sym
        }
        if !item.dismissAfterTrigger {
            obj["dismissAfterTrigger"] = false
        }
        return obj
    }

    // MARK: - Grid Pointer Levels & Virtual Keyboard Pages Parsers / Encoders

    private static func parseGridLevelSpec(
        _ raw: Any,
        path: String,
        ctx: inout ParseContext
    ) -> GridLevelSpec? {
        guard let obj = raw as? [String: Any] else {
            ctx.error(path, L10n.tr("diag.codec.gridLevelMustBeObject"))
            return nil
        }

        let explicitMode = obj["mode"] as? String
        if obj["mode"] != nil, explicitMode == nil {
            ctx.error("\(path).mode", L10n.tr("diag.codec.gridModeMustBeString"))
            return nil
        }

        let isCombo = explicitMode == "combo" || (explicitMode == nil && (obj["stage0"] != nil || obj["stage1"] != nil))
        if isCombo {
            guard let rawStage0 = obj["stage0"] else {
                ctx.error("\(path).stage0", L10n.tr("diag.codec.comboNeedsStage0"))
                return nil
            }
            guard let rawStage1 = obj["stage1"] else {
                ctx.error("\(path).stage1", L10n.tr("diag.codec.comboNeedsStage1"))
                return nil
            }
            let s0 = parseGridStageSpec(rawStage0, path: "\(path).stage0", ctx: &ctx)
            let s1 = parseGridStageSpec(rawStage1, path: "\(path).stage1", ctx: &ctx)
            guard let s0, let s1 else { return nil }
            return .combo(stage0: s0, stage1: s1)
        }

        if let explicitMode, explicitMode != "single" {
            ctx.error("\(path).mode", L10n.tr("diag.codec.unknownGridMode", explicitMode))
            return nil
        }

        let stageSource: Any = obj["stage"] ?? obj
        let stagePath = obj["stage"] != nil ? "\(path).stage" : path
        guard let stage = parseGridStageSpec(stageSource, path: stagePath, ctx: &ctx) else {
            return nil
        }
        return .single(stage)
    }

    private static func parseGridStageSpec(
        _ raw: Any,
        path: String,
        ctx: inout ParseContext
    ) -> GridStageSpec? {
        guard let obj = raw as? [String: Any] else {
            ctx.error(path, L10n.tr("diag.codec.gridStageMustBeObject"))
            return nil
        }
        guard let rows = asInt(obj["rows"]), rows >= 1 else {
            ctx.error("\(path).rows", L10n.tr("diag.codec.mustBePositiveInt"))
            return nil
        }
        guard let cols = asInt(obj["cols"]), cols >= 1 else {
            ctx.error("\(path).cols", L10n.tr("diag.codec.mustBePositiveInt"))
            return nil
        }
        guard let rawKeys = obj["keys"] as? [Any] else {
            ctx.error("\(path).keys", L10n.tr("diag.codec.mustBeKeyNameArray"))
            return nil
        }
        var keys: [KeyID] = []
        for (idx, item) in rawKeys.enumerated() {
            if let s = item as? String, !s.isEmpty {
                keys.append(KeyID(s))
            } else {
                ctx.error("\(path).keys[\(idx)]", L10n.tr("diag.codec.mustBeNonEmptyKeyName"))
            }
        }
        var labels: [String] = []
        if let rawLabels = obj["labels"] {
            guard let arr = rawLabels as? [Any] else {
                ctx.error("\(path).labels", L10n.tr("diag.codec.mustBeStringArray"))
                return nil
            }
            for (idx, item) in arr.enumerated() {
                if let s = item as? String {
                    labels.append(s)
                } else {
                    ctx.error("\(path).labels[\(idx)]", L10n.tr("diag.codec.mustBeString"))
                }
            }
        } else {
            labels = keys.map(\.rawValue)
        }
        return GridStageSpec(rows: rows, cols: cols, keys: keys, labels: labels)
    }

    internal static func encodeGridStageSpec(_ s: GridStageSpec) -> [String: Any] {
        [
            "rows": s.rows,
            "cols": s.cols,
            "keys": s.keys.map(\.rawValue),
            "labels": s.labels,
        ]
    }

    internal static func encodeGridLevelSpec(_ level: GridLevelSpec) -> [String: Any] {
        switch level {
        case .single(let stage):
            return [
                "mode": "single",
                "rows": stage.rows,
                "cols": stage.cols,
                "keys": stage.keys.map(\.rawValue),
                "labels": stage.labels,
            ]
        case .combo(let stage0, let stage1):
            return [
                "mode": "combo",
                "stage0": encodeGridStageSpec(stage0),
                "stage1": encodeGridStageSpec(stage1),
            ]
        }
    }

    private static func applyVirtualKeyboardPagesOverlay(
        _ rawPages: Any,
        into pages: inout [VirtualKeyboardPageSpec],
        ctx: inout ParseContext
    ) {
        // Form A: Full ordered array of pages (e.g. GUI save / full export)
        if let pageArray = rawPages as? [Any] {
            var replaced: [VirtualKeyboardPageSpec] = []
            for (idx, item) in pageArray.enumerated() {
                let pPath = "tools.virtualKeyboard.pages[\(idx)]"
                guard let obj = item as? [String: Any] else {
                    ctx.error(pPath, L10n.tr("diag.codec.pageMustBeObject"))
                    continue
                }
                guard let id = obj["id"] as? String, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    ctx.error("\(pPath).id", L10n.tr("diag.codec.pageNeedsID"))
                    continue
                }
                if let parsed = parseVirtualKeyboardPage(
                    id: id,
                    obj: obj,
                    existing: nil,
                    path: pPath,
                    ctx: &ctx
                ) {
                    replaced.append(parsed)
                }
            }
            pages = replaced
            return
        }

        // Form B: Keyed object map by page ID for VS-Code-style incremental override / hide (`null`) / add
        guard let pagesDict = rawPages as? [String: Any] else {
            ctx.error("tools.virtualKeyboard.pages", L10n.tr("diag.codec.pagesMustBeMapOrArray"))
            return
        }

        var orderedIDs = pages.map(\.id)
        var pageByID: [String: VirtualKeyboardPageSpec] = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) })

        for pageID in pagesDict.keys.sorted() {
            let pPath = "tools.virtualKeyboard.pages.\(pageID)"
            let rawVal = pagesDict[pageID]
            if rawVal is NSNull {
                pageByID.removeValue(forKey: pageID)
                orderedIDs.removeAll { $0 == pageID }
                continue
            }
            guard let obj = rawVal as? [String: Any] else {
                ctx.error(pPath, L10n.tr("diag.codec.pageMustBeObjectOrNull"))
                continue
            }
            if let merged = parseVirtualKeyboardPage(
                id: pageID,
                obj: obj,
                existing: pageByID[pageID],
                path: pPath,
                ctx: &ctx
            ) {
                pageByID[pageID] = merged
                if !orderedIDs.contains(pageID) {
                    orderedIDs.append(pageID)
                }
            }
        }

        pages = orderedIDs.compactMap { pageByID[$0] }
    }

    private static func applyVirtualKeyboardPageOrder(
        _ rawPageOrder: Any,
        into pages: inout [VirtualKeyboardPageSpec],
        ctx: inout ParseContext
    ) {
        guard let arr = rawPageOrder as? [Any] else {
            ctx.error("tools.virtualKeyboard.pageOrder", L10n.tr("diag.codec.pageOrderMustBeStringArray"))
            return
        }
        let byID = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) })
        var ordered: [VirtualKeyboardPageSpec] = []
        var seen = Set<String>()
        for (idx, item) in arr.enumerated() {
            guard let id = item as? String, !id.isEmpty else {
                ctx.error("tools.virtualKeyboard.pageOrder[\(idx)]", L10n.tr("diag.codec.pageIDNonEmpty"))
                continue
            }
            guard let page = byID[id] else {
                ctx.error("tools.virtualKeyboard.pageOrder[\(idx)]", L10n.tr("diag.codec.pageNotFound", id))
                continue
            }
            if seen.insert(id).inserted {
                ordered.append(page)
            }
        }
        pages = ordered
    }

    private static func parseVirtualKeyboardPage(
        id: String,
        obj: [String: Any],
        existing: VirtualKeyboardPageSpec?,
        path: String,
        ctx: inout ParseContext
    ) -> VirtualKeyboardPageSpec? {
        let allowed: Set<String> = ["id", "name", "rows", "cols", "replace", "includeModifierRow", "grid", "cells"]
        for k in obj.keys.sorted() where !allowed.contains(k) {
            ctx.warning("\(path).\(k)", L10n.tr("diag.codec.unknownVKPageField", k))
        }

        var replaceAll = false
        if let rawReplace = obj["replace"] {
            if let b = asBool(rawReplace) { replaceAll = b } else { ctx.error("\(path).replace", L10n.tr("diag.codec.mustBeBool")) }
        }

        var includeModifierRow = false
        if let rawModRow = obj["includeModifierRow"] {
            if let b = asBool(rawModRow) { includeModifierRow = b } else { ctx.error("\(path).includeModifierRow", L10n.tr("diag.codec.mustBeBool")) }
        }

        var name = existing?.name ?? id
        if let rawName = obj["name"] {
            if let s = rawName as? String {
                name = s
            } else {
                ctx.error("\(path).name", L10n.tr("diag.codec.mustBeString"))
            }
        }

        // Case 1: 2D row matrix `grid: [[Cell | null]]`
        if let rawGrid = obj["grid"] {
            guard let rowList = rawGrid as? [Any], !rowList.isEmpty else {
                ctx.error("\(path).grid", L10n.tr("diag.codec.mustBeNonEmpty2DArray"))
                return nil
            }
            var parsedCells: [VirtualKeyboardCell] = []
            var expectedCols: Int?
            for (rIdx, rawRow) in rowList.enumerated() {
                guard let colList = rawRow as? [Any], !colList.isEmpty else {
                    ctx.error("\(path).grid[\(rIdx)]", L10n.tr("diag.codec.eachRowNonEmptyArray"))
                    return nil
                }
                if let exp = expectedCols {
                    if colList.count != exp {
                        ctx.error("\(path).grid[\(rIdx)]", L10n.tr("diag.codec.colCountMismatch", colList.count, exp))
                        return nil
                    }
                } else {
                    expectedCols = colList.count
                }
                for (cIdx, rawCell) in colList.enumerated() {
                    if let cell = parseVirtualKeyboardCell(rawCell, path: "\(path).grid[\(rIdx)][\(cIdx)]", ctx: &ctx) {
                        parsedCells.append(cell)
                    } else {
                        parsedCells.append(.empty)
                    }
                }
            }
            var rowsCount = rowList.count
            let colsCount = expectedCols ?? 1
            if includeModifierRow {
                if colsCount == VirtualKeyboardConfig.sharedModifierRow.count {
                    parsedCells.append(contentsOf: VirtualKeyboardConfig.sharedModifierRow)
                    rowsCount += 1
                } else {
                    ctx.error("\(path).includeModifierRow", L10n.tr("diag.codec.includeModRowColsCount", VirtualKeyboardConfig.sharedModifierRow.count, colsCount))
                }
            }
            if let explicitRows = asInt(obj["rows"]), explicitRows != rowsCount {
                ctx.error("\(path).rows", L10n.tr("diag.codec.rowsMismatch", explicitRows, rowsCount))
            }
            if let explicitCols = asInt(obj["cols"]), explicitCols != colsCount {
                ctx.error("\(path).cols", L10n.tr("diag.codec.colsMismatch", explicitCols, colsCount))
            }
            return VirtualKeyboardPageSpec(id: id, name: name, rows: rowsCount, cols: colsCount, cells: parsedCells)
        }

        // Case 2: Flat array `cells: [Cell | null]`
        if let rawCellsArr = obj["cells"] as? [Any] {
            var rowsCount = asInt(obj["rows"]) ?? existing?.rows ?? 0
            let colsCount = asInt(obj["cols"]) ?? existing?.cols ?? 0
            guard rowsCount >= 1 else {
                ctx.error("\(path).rows", L10n.tr("diag.codec.flatCellsNeedRows"))
                return nil
            }
            guard colsCount >= 1 else {
                ctx.error("\(path).cols", L10n.tr("diag.codec.flatCellsNeedCols"))
                return nil
            }
            var parsedCells: [VirtualKeyboardCell] = []
            parsedCells.reserveCapacity(rawCellsArr.count + (includeModifierRow ? VirtualKeyboardConfig.sharedModifierRow.count : 0))
            for (idx, rawCell) in rawCellsArr.enumerated() {
                if let cell = parseVirtualKeyboardCell(rawCell, path: "\(path).cells[\(idx)]", ctx: &ctx) {
                    parsedCells.append(cell)
                } else {
                    parsedCells.append(.empty)
                }
            }
            if includeModifierRow {
                if colsCount == VirtualKeyboardConfig.sharedModifierRow.count {
                    parsedCells.append(contentsOf: VirtualKeyboardConfig.sharedModifierRow)
                    rowsCount += 1
                } else {
                    ctx.error("\(path).includeModifierRow", L10n.tr("diag.codec.includeModRowCols", VirtualKeyboardConfig.sharedModifierRow.count))
                }
            }
            return VirtualKeyboardPageSpec(id: id, name: name, rows: rowsCount, cols: colsCount, cells: parsedCells)
        }

        // Case 3: Coordinate patch map `cells: { "r1c8": Cell | null }` or metadata-only update
        var rowsCount = existing?.rows ?? 5
        var colsCount = existing?.cols ?? 10
        if let rawR = obj["rows"] {
            if let r = asInt(rawR), r >= 1 { rowsCount = r } else { ctx.error("\(path).rows", L10n.tr("diag.codec.mustBePositiveInt")) }
        }
        if let rawC = obj["cols"] {
            if let c = asInt(rawC), c >= 1 { colsCount = c } else { ctx.error("\(path).cols", L10n.tr("diag.codec.mustBePositiveInt")) }
        }

        var cells: [VirtualKeyboardCell]
        if let existing, !replaceAll, existing.rows == rowsCount, existing.cols == colsCount {
            cells = existing.cells
        } else {
            cells = Array(repeating: .empty, count: rowsCount * colsCount)
            if includeModifierRow && colsCount == VirtualKeyboardConfig.sharedModifierRow.count && rowsCount >= 1 {
                let start = (rowsCount - 1) * colsCount
                for c in 0..<colsCount {
                    cells[start + c] = VirtualKeyboardConfig.sharedModifierRow[c]
                }
            }
        }

        if let rawCellsObj = obj["cells"] {
            guard let patchMap = rawCellsObj as? [String: Any] else {
                ctx.error("\(path).cells", L10n.tr("diag.codec.cellsMustBePatchOrArray"))
                return nil
            }
            for coordKey in patchMap.keys.sorted() {
                let cPath = "\(path).cells.\(coordKey)"
                guard let (r, c) = parseGridCoordinate(coordKey) else {
                    ctx.error(cPath, L10n.tr("diag.codec.invalidCoordKey", coordKey))
                    continue
                }
                guard r >= 0, r < rowsCount, c >= 0, c < colsCount else {
                    ctx.error(cPath, L10n.tr("diag.codec.coordOutOfRange", r, c, rowsCount, colsCount))
                    continue
                }
                if let cell = parseVirtualKeyboardCell(patchMap[coordKey] as Any, path: cPath, ctx: &ctx) {
                    cells[r * colsCount + c] = cell
                }
            }
        } else if existing == nil {
            ctx.error(path, L10n.tr("diag.codec.newPageNeedsGridOrCells"))
            return nil
        }

        return VirtualKeyboardPageSpec(id: id, name: name, rows: rowsCount, cols: colsCount, cells: cells)
    }

    private static func parseGridCoordinate(_ raw: String) -> (row: Int, col: Int)? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.hasPrefix("r"), let cIdx = s.firstIndex(of: "c") {
            let rowStr = s[s.index(after: s.startIndex)..<cIdx]
            let colStr = s[s.index(after: cIdx)...]
            if let r = Int(rowStr), let c = Int(colStr) {
                return (r, c)
            }
        }
        let commaParts = s.split(separator: ",")
        if commaParts.count == 2,
           let r = Int(commaParts[0].trimmingCharacters(in: .whitespaces)),
           let c = Int(commaParts[1].trimmingCharacters(in: .whitespaces)) {
            return (r, c)
        }
        return nil
    }

    private static func parseVirtualKeyboardCell(
        _ raw: Any,
        path: String,
        ctx: inout ParseContext
    ) -> VirtualKeyboardCell? {
        if raw is NSNull {
            return .empty
        }
        if let str = raw as? String {
            if str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return .empty
            }
            ctx.error(path, L10n.tr("diag.codec.cellNonEmptyString", str))
            return nil
        }
        guard let obj = raw as? [String: Any] else {
            ctx.error(path, L10n.tr("diag.codec.cellMustBeObjectOrNull"))
            return nil
        }

        let allowed: Set<String> = [
            "label", "shiftedLabel", "chineseLabel", "chineseShiftedLabel",
            "action", "absorbsModifiers", "control", "modifier",
        ]
        for k in obj.keys.sorted() where !allowed.contains(k) {
            ctx.warning("\(path).\(k)", L10n.tr("diag.codec.unknownCellField", k))
        }

        let hasAction = obj["action"] != nil && !(obj["action"] is NSNull)
        let hasControl = obj["control"] != nil && !(obj["control"] is NSNull)
        if hasAction && hasControl {
            ctx.error(path, L10n.tr("diag.codec.cellBothActionAndControl"))
            return nil
        }
        if !hasAction && !hasControl {
            ctx.error(path, L10n.tr("diag.codec.cellNeedsActionOrControl"))
            return nil
        }

        let explicitLabel: String?
        if let rawLabel = obj["label"], !(rawLabel is NSNull) {
            if let s = rawLabel as? String {
                explicitLabel = s
            } else {
                ctx.error("\(path).label", L10n.tr("diag.codec.mustBeString"))
                return nil
            }
        } else {
            explicitLabel = nil
        }

        var shiftedLabel: String?
        if let rawShifted = obj["shiftedLabel"], !(rawShifted is NSNull) {
            if let s = rawShifted as? String { shiftedLabel = s } else { ctx.error("\(path).shiftedLabel", L10n.tr("diag.codec.mustBeString")) }
        }
        var chineseLabel: String?
        if let rawZh = obj["chineseLabel"], !(rawZh is NSNull) {
            if let s = rawZh as? String { chineseLabel = s } else { ctx.error("\(path).chineseLabel", L10n.tr("diag.codec.mustBeString")) }
        }
        var chineseShiftedLabel: String?
        if let rawZhShift = obj["chineseShiftedLabel"], !(rawZhShift is NSNull) {
            if let s = rawZhShift as? String { chineseShiftedLabel = s } else { ctx.error("\(path).chineseShiftedLabel", L10n.tr("diag.codec.mustBeString")) }
        }

        if hasControl {
            guard let ctrlStr = obj["control"] as? String else {
                ctx.error("\(path).control", L10n.tr("diag.codec.mustBeString"))
                return nil
            }
            let control: VirtualKeyboardControl
            let defaultLabel: String
            if ctrlStr == "empty" {
                return .empty
            } else if ctrlStr == "clearModifiers" {
                control = .clearModifiers
                defaultLabel = "Clr"
            } else if ctrlStr == "cycleDockPosition" {
                control = .cycleDockPosition
                defaultLabel = "Dock"
            } else if ctrlStr == "switchMonitor" {
                control = .switchMonitor
                defaultLabel = "Disp"
            } else if ctrlStr == "dismiss" {
                control = .dismiss
                defaultLabel = "Exit"
            } else if ctrlStr == "modifier" {
                guard let modStr = obj["modifier"] as? String, let mod = KeyChordDSL.parseModifier(modStr) else {
                    ctx.error("\(path).modifier", L10n.tr("diag.codec.modifierControlNeedsMod"))
                    return nil
                }
                control = .modifier(mod)
                defaultLabel = mod.canonicalSymbol
            } else if ctrlStr.hasPrefix("modifier:") {
                let modStr = String(ctrlStr.dropFirst("modifier:".count))
                guard let mod = KeyChordDSL.parseModifier(modStr) else {
                    ctx.error("\(path).control", L10n.tr("diag.codec.invalidModifier", modStr))
                    return nil
                }
                control = .modifier(mod)
                defaultLabel = mod.canonicalSymbol
            } else {
                ctx.error("\(path).control", L10n.tr("diag.codec.unknownVKControl", ctrlStr))
                return nil
            }

            return VirtualKeyboardCell(
                label: explicitLabel ?? defaultLabel,
                shiftedLabel: shiftedLabel,
                chineseLabel: chineseLabel,
                chineseShiftedLabel: chineseShiftedLabel,
                kind: .control(control)
            )
        }

        guard let action = parseAction(obj["action"] as Any, path: "\(path).action", ctx: &ctx) else {
            return nil
        }

        let absorbsModifiers: Bool
        if let rawAbsorb = obj["absorbsModifiers"], !(rawAbsorb is NSNull) {
            if let b = asBool(rawAbsorb) {
                absorbsModifiers = b
            } else {
                ctx.error("\(path).absorbsModifiers", L10n.tr("diag.codec.mustBeBool"))
                absorbsModifiers = false
            }
        } else {
            if case .input(.keyChord) = action {
                absorbsModifiers = true
            } else {
                absorbsModifiers = false
            }
        }

        return VirtualKeyboardCell(
            label: explicitLabel ?? action.defaultHUDLabel,
            shiftedLabel: shiftedLabel,
            chineseLabel: chineseLabel,
            chineseShiftedLabel: chineseShiftedLabel,
            kind: .action(action, absorbsModifiers: absorbsModifiers)
        )
    }

    internal static func encodeVirtualKeyboardPage(_ page: VirtualKeyboardPageSpec) -> [String: Any] {
        var grid: [[Any]] = []
        grid.reserveCapacity(page.rows)
        for r in 0..<page.rows {
            var rowArr: [Any] = []
            rowArr.reserveCapacity(page.cols)
            for c in 0..<page.cols {
                let idx = r * page.cols + c
                let cell = idx < page.cells.count ? page.cells[idx] : .empty
                rowArr.append(encodeVirtualKeyboardCell(cell))
            }
            grid.append(rowArr)
        }
        return [
            "id": page.id,
            "name": page.name,
            "rows": page.rows,
            "cols": page.cols,
            "grid": grid,
        ]
    }

    internal static func encodeVirtualKeyboardCell(_ cell: VirtualKeyboardCell) -> Any {
        if cell.isEmpty {
            return NSNull()
        }
        var obj: [String: Any] = ["label": cell.label]
        if let shifted = cell.shiftedLabel { obj["shiftedLabel"] = shifted }
        if let zh = cell.chineseLabel { obj["chineseLabel"] = zh }
        if let zhShifted = cell.chineseShiftedLabel { obj["chineseShiftedLabel"] = zhShifted }
        switch cell.kind {
        case .action(let action, let absorbs):
            obj["action"] = encodeAction(action)
            let defaultAbsorbs: Bool = if case .input(.keyChord) = action { true } else { false }
            if absorbs != defaultAbsorbs {
                obj["absorbsModifiers"] = absorbs
            }
        case .control(let ctrl):
            switch ctrl {
            case .empty:
                return NSNull()
            case .modifier(let mod):
                obj["control"] = "modifier:\(KeyChordDSL.formatModifier(mod))"
            case .clearModifiers:
                obj["control"] = "clearModifiers"
            case .cycleDockPosition:
                obj["control"] = "cycleDockPosition"
            case .switchMonitor:
                obj["control"] = "switchMonitor"
            case .dismiss:
                obj["control"] = "dismiss"
            }
        }
        return obj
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
