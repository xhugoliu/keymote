import Foundation
import Testing
@testable import KeymoteCore

@Suite("外部声明式配置 JSONC / DSL / 合并 / 校验")
struct ProfileConfigTests {
    @Test("JSONC 剥离行注释、块注释与尾逗号，同时保留字符串内斜杠与精确行号")
    func jsoncStripsCommentsAndTrailingCommasPreservingLines() throws {
        let src = """
        {
          // 行注释
          "url": "https://example.com/*not-a-comment*/",
          /* 跨行
             块注释 */
          "arr": [1, 2, ],
          "obj": { "a": true, },
        }
        """
        let stripped = JSONCPreprocessor.strip(src)
        #expect(stripped.error == nil)
        let parsed = try JSONSerialization.jsonObject(with: stripped.jsonData) as? [String: Any]
        #expect(parsed?["url"] as? String == "https://example.com/*not-a-comment*/")
        #expect((parsed?["arr"] as? [Int]) == [1, 2])
        #expect((parsed?["obj"] as? [String: Bool])?["a"] == true)

        // Line count preserved 1-to-1
        let strippedText = String(decoding: stripped.jsonData, as: UTF8.self)
        #expect(strippedText.split(separator: "\n", omittingEmptySubsequences: false).count == src.split(separator: "\n", omittingEmptySubsequences: false).count)

        // Unterminated block comment reports exact starting line
        let bad = "{\n  /* unclosed\n  \"a\": 1\n}"
        let badRes = JSONCPreprocessor.strip(bad)
        #expect(badRes.error?.line == 2)
        #expect(badRes.error?.column == 3)
    }

    @Test("KeyChordDSL 双向解析与格式化：左右纯修饰键、primary 别名、标点与 Keypad")
    func keyChordDSLRoundTripsAndResolvesAliases() throws {
        // Pure left/right modifier-only chords & fn
        let leftTriMod = try KeyChordDSL.parseChord("lctrl+lshift+lcmd").get()
        #expect(leftTriMod == KeyChord(modifiers: [.leftControl, .leftShift, .leftCommand], key: nil))
        #expect(KeyChordDSL.formatChord(leftTriMod) == "lctrl+lshift+lcmd")

        let rightTriMod = try KeyChordDSL.parseChord("rctrl+rshift+rcmd").get()
        #expect(rightTriMod == KeyChord(modifiers: [.rightControl, .rightShift, .rightCommand], key: nil))
        #expect(KeyChordDSL.formatChord(rightTriMod) == "rctrl+rshift+rcmd")

        let fnChord = try KeyChordDSL.parseChord("fn").get()
        #expect(fnChord == DefaultKeymap.defaultVoiceToggleChord)
        #expect(KeyChordDSL.formatChord(fnChord) == "fn")

        // Cross-platform primary alias & punctuation
        let primaryBack = try KeyChordDSL.parseChord("primary+[").get()
        #expect(primaryBack == KeyChord(modifiers: [.leftCommand], key: .leftBracket))
        #expect(KeyChordDSL.formatChord(primaryBack) == "lcmd+leftBracket")

        // Keypad & digits
        let kpPlus = try KeyChordDSL.parseChord("opt+kpPlus").get()
        #expect(kpPlus == KeyChord(modifiers: [.leftOption], key: .keypadPlus))
        #expect(KeyChordDSL.formatChord(kpPlus) == "lopt+kpPlus")

        let digitChord = try KeyChordDSL.parseChord("cmd+1").get()
        #expect(digitChord == KeyChord(modifiers: [.leftCommand], key: .digit1))
        #expect(KeyChordDSL.formatChord(digitChord) == "lcmd+1")

        // Reject invalid chords cleanly
        if case .success = KeyChordDSL.parseChord("cmd+a+b") {
            Issue.record("Should reject multiple primary keys")
        }
        if case .success = KeyChordDSL.parseChord("cmd+") {
            Issue.record("Should reject trailing separator")
        }
        if case .success = KeyChordDSL.parseChord("cmd+nonexistent") {
            Issue.record("Should reject unknown key token")
        }
    }

    @Test("内置默认 KeymoteProfile 导出扁平 JSON 后可 100% 无损回读")
    func exportAndReloadBuiltinProfileRoundTripsLosslessly() throws {
        let builtin = KeymoteProfile.builtinDefault()
        let exported = try ProfileCodec.exportJSON(profile: builtin)
        let loaded = ProfileCodec.load(jsonc: exported)

        #expect(loaded.errors.isEmpty)
        #expect(loaded.warnings.isEmpty)
        #expect(loaded.profile == builtin)
    }

    @Test("精简启动模板与示例配置解析零错误")
    func starterTemplateLoadsCleanly() {
        let res = ProfileCodec.load(jsonc: ProfileCodec.starterTemplateJSONC)
        #expect(res.errors.isEmpty)
        #expect(res.profile == KeymoteProfile.builtinDefault())
    }

    @Test("预设增量覆盖、共享模板展开、null 禁键、全局 motion 传播与按需层分离")
    func presetMergeTemplatesNullDisableMotionAndOnDemandLayers() throws {
        let jsonc = """
        {
          "$schema": "./keymote.schema.json",
          "schemaVersion": 1,
          "extends": "builtin:default",
          "motion": {
            "pointer": { "maxSpeedPtPerSec": 1500 },
            "scroll": { "invertDirection": true }
          },
          "templates": {
            "anchors": {
              "power": { "tap": "cycleLayer:next", "hold": "overview", "holdMs": 260 },
              "tv": { "tap": "tool:virtualKeyboard" }
            }
          },
          "layers": {
            "window": {
              "bindings": {
                "menu": null,
                "voice": {
                  "tap": "voiceToggle:lopt+space*2",
                  "doubleTap": "os:cycleVoiceMicSource",
                  "hold": "voicePTT:ropt+space",
                  "holdMs": 210
                }
              }
            },
            "notes": {
              "name": "笔记",
              "useTemplates": ["anchors"],
              "bindings": {
                "left": { "tap": "key:primary+[" },
                "right": { "tap": "key:primary+]" },
                "home": {
                  "tap": {
                    "type": "macro",
                    "label": "新建并聚焦",
                    "defaultDelayMs": 20,
                    "steps": ["key:primary+t", { "delayMs": 40 }, "key:primary+l"]
                  }
                }
              }
            }
          },
          "appRules": [
            { "bundleIDs": ["com.apple.Notes"], "layer": "notes" }
          ],
          "voice": {
            "commitGraceMs": 300,
            "drainTimeoutMs": 400
          },
          "tools": {
            "gridPointer": {
              "showDiagonals": false,
              "nextActionAltKey": null
            },
            "virtualKeyboard": {
              "initialDockPosition": "top",
              "backHoldModifier": "lcmd"
            }
          }
        }
        """

        let res = ProfileCodec.load(jsonc: jsonc)
        #expect(res.errors.isEmpty)
        let profile = try #require(res.profile)

        // Window (base) layer kept inherited keys, disabled `menu`, updated `voice` (with tapCount=2), and propagated global `motion`
        let window = try #require(profile.keymap.layers[.window])
        #expect(window.bindings[.menu] == nil)
        #expect(window.bindings[.ok]?.tap == .mouseClick(.left))
        #expect(window.bindings[.voice]?.tap == .voiceToggle(KeyChord(modifiers: [.leftOption], key: .space), tapCount: 2))
        if case .continuous(.movePointer(.up, let p)) = window.bindings[.up]?.hold {
            #expect(p.maxSpeedPtPerSec == 1500)
        } else {
            Issue.record("Expected inherited D-pad up pointer move to pick up global motion.pointer")
        }
        if case .continuous(.smoothScroll(.up, let s)) = window.bindings[.volUp]?.hold {
            #expect(s.invertDirection == true)
        } else {
            Issue.record("Expected inherited Vol+ smooth scroll to pick up global motion.scroll")
        }

        // `notes` is an on-demand App layer (excluded from Power cycleLayerIDs, included in allOrderedLayerIDs)
        let notesID = LayerID("notes")
        #expect(profile.keymap.cycleLayerIDs == [.window, .tab, .media])
        #expect(profile.keymap.allOrderedLayerIDs == [.window, .tab, .media, notesID])
        #expect(!profile.keymap.isCycleLayer(notesID))
        L10n.withLanguage(.zhHans) {
            #expect(profile.keymap.onDemandRoleBadge(for: notesID) == "应用")
        }
        L10n.withLanguage(.en) {
            #expect(profile.keymap.onDemandRoleBadge(for: notesID) == "App")
        }
        #expect(profile.keymap.layers[notesID]?.bindings[.tv]?.tap == .openTool(.virtualKeyboard))

        // Tools & voice timing overrides applied
        #expect(profile.voiceTiming.commitGraceMs == 300)
        #expect(profile.voiceTiming.drainTimeoutMs == 400)
        #expect(profile.gridPointer.showDiagonals == false)
        #expect(profile.gridPointer.nextActionAltKey == nil)
        #expect(profile.virtualKeyboard.initialDockPosition == .top)
        #expect(profile.virtualKeyboard.backHoldModifier == .leftCommand)

        // Exporting this custom profile (including `nextActionAltKey == nil`) round-trips cleanly
        let exported = try ProfileCodec.exportJSON(profile: profile)
        let reloaded = ProfileCodec.load(jsonc: exported)
        #expect(reloaded.errors.isEmpty)
        #expect(reloaded.profile == profile)
    }

    @Test("Power 单击仅循环 layerOrder 主循环层，跳过按需 App 自动层；总览仍展示按需层及角色标签")
    func engineCyclesOnlyPrimaryLayersWhileOverviewShowsOnDemandLayers() throws {
        let jsonc = """
        {
          "extends": "builtin:default",
          "layers": {
            "safari": {
              "name": "浏览器",
              "bindings": {
                "power": { "tap": "cycleLayer:next", "hold": "overview" },
                "left": { "tap": "key:primary+[" }
              }
            }
          },
          "appRules": [
            { "bundleIDs": ["com.apple.Safari"], "layer": "safari" }
          ]
        }
        """
        let profile = try #require(ProfileCodec.load(jsonc: jsonc).profile)
        var engine = KeymoteEngine(profile: profile)

        // Power cycle stays strictly across Window -> Tab -> Media -> Window (never cycles into on-demand Safari)
        _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: 10_000_000)))
        let toTab = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: 40_000_000)))
        #expect(toTab.hud.activeLayerID == .tab)

        _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: 60_000_000)))
        let toMedia = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: 90_000_000)))
        #expect(toMedia.hud.activeLayerID == .media)

        _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: 100_000_000)))
        let backWindow = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: 130_000_000)))
        #expect(backWindow.hud.activeLayerID == .window)

        // HUD snapshot exposes cycle vs on-demand metadata cleanly
        try L10n.withLanguage(.zhHans) {
            let refreshed = engine.handle(.refreshLocalization(profile: profile))
            let safariItem = try #require(refreshed.hud.availableLayers.first { $0.id == LayerID("safari") })
            #expect(!safariItem.isCycleLayer)
            #expect(safariItem.roleBadge == "应用")
        }
        try L10n.withLanguage(.en) {
            let refreshed = engine.handle(.refreshLocalization(profile: profile))
            let safariItem = try #require(refreshed.hud.availableLayers.first { $0.id == LayerID("safari") })
            #expect(!safariItem.isCycleLayer)
            #expect(safariItem.roleBadge == "App")
        }

        // Reloading profile closes any open tool and keeps all 4 built-in toolReferences (including Tool Palette)
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: 200_000_000)))
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: 240_000_000)))
        _ = engine.handle(.timerFired(.doubleTap, atNs: 440_000_000))
        #expect(engine.activeToolID == .virtualKeyboard)
        let reloadOut = engine.handle(.reloadProfile(KeymoteProfile.builtinDefault(), atNs: 500_000_000))
        #expect(reloadOut.effects.contains(.closeTool(.virtualKeyboard)))
        #expect(reloadOut.hud.activeToolID == nil)
        #expect(reloadOut.hud.availableLayers.map(\.id) == [.window, .tab, .media])
        #expect(reloadOut.hud.availableTools.map(\.id) == [.gridPointer, .virtualKeyboard, .toolPalette, .appSwitcher])
        let locOut = engine.handle(.refreshLocalization(profile: KeymoteProfile.builtinDefault()))
        #expect(locOut.hud.availableTools.map(\.id) == [.gridPointer, .virtualKeyboard, .toolPalette, .appSwitcher])
    }

    @Test("语义校验捕获非法引用、删除 baseLayer、非法速度曲线，并对外部命令与预留字段产出警告")
    func validatorReportsStructuredErrorsAndWarnings() {
        // 1a. Parse-stage error: unknown template reference
        let missingTemplateJSONC = """
        {
          "extends": "builtin:default",
          "layers": {
            "broken": {
              "name": "坏层",
              "useTemplates": ["missingTemplate"]
            }
          }
        }
        """
        let missingTemplateRes = ProfileCodec.load(jsonc: missingTemplateJSONC)
        #expect(missingTemplateRes.profile == nil)
        #expect(missingTemplateRes.errors.contains { $0.path.contains("useTemplates") })

        // 1b. Semantic validation errors: deleted baseLayer ("window"), dangling appRule layer, invalid motion, bad voiceToggle tapCount
        let brokenJSONC = """
        {
          "extends": "builtin:default",
          "motion": { "pointer": { "startSpeedPtPerSec": 1500, "maxSpeedPtPerSec": 500 } },
          "layers": {
            "window": null,
            "broken": {
              "name": "坏层",
              "bindings": {
                "ok": { "tap": "layer:ghostLayer" },
                "tv": { "tap": "tool:nonexistentTool" },
                "voice": { "tap": "voiceToggle:fn*5" }
              }
            }
          },
          "appRules": [
            { "bundleIDs": [], "layer": "ghostLayer" }
          ]
        }
        """
        let brokenRes = ProfileCodec.load(jsonc: brokenJSONC)
        #expect(brokenRes.profile == nil)
        #expect(brokenRes.errors.contains { $0.path == "baseLayer" })
        #expect(brokenRes.errors.contains { $0.path.contains("voice.tap.tapCount") })
        #expect(brokenRes.errors.contains { $0.path.contains("motion.pointer") })
        #expect(brokenRes.errors.contains { $0.path.contains("appRules[0]") })

        // 2. Non-blocking warnings: runCommand while disabled, unknown top-level field
        let warningJSONC = """
        {
          "extends": "builtin:default",
          "futureHint": true,
          "layers": {
            "window": {
              "bindings": {
                "home": {
                  "tap": { "type": "runCommand", "executable": "/usr/local/bin/filmwmctl", "arguments": ["focus", "left"], "label": "左窗" }
                }
              }
            }
          }
        }
        """
        L10n.withLanguage(.zhHans) {
            let warnRes = ProfileCodec.load(jsonc: warningJSONC, allowExternalCommands: false)
            #expect(warnRes.isValid)
            #expect(warnRes.profile?.externalCommands().count == 1)
            #expect(warnRes.warnings.contains { $0.path == "futureHint" })
            #expect(warnRes.warnings.contains { $0.message.contains("外部命令") })
        }
        L10n.withLanguage(.en) {
            let warnResEn = ProfileCodec.load(jsonc: warningJSONC, allowExternalCommands: false)
            #expect(warnResEn.isValid)
            #expect(warnResEn.warnings.contains { $0.message.contains("external command") })
        }
    }

    @Test("虚拟键盘 pages 增量单格补丁、隐藏内置页、新增带共享修饰栏的自定义页与 pageOrder 往返无损")
    func virtualKeyboardPagesPatchHideAddAndRoundTrip() throws {
        let jsonc = """
        {
          "schemaVersion": 1,
          "extends": "builtin:default",
          "tools": {
            "virtualKeyboard": {
              "pageOrder": ["input", "system", "macros"],
              "pages": {
                "keypad": null,
                "system": {
                  "cells": {
                    "r0c9": {
                      "label": "左窗",
                      "action": { "type": "runCommand", "executable": "/usr/local/bin/filmwmctl", "arguments": ["focus", "left"], "label": "左窗" }
                    },
                    "3,8": null
                  }
                },
                "macros": {
                  "name": "宏",
                  "includeModifierRow": true,
                  "grid": [
                    [
                      { "label": "全屏", "action": "key:lctrl+lcmd+f", "absorbsModifiers": false },
                      { "label": "调度", "action": "os:missionControl" },
                      null, null, null, null, null, null, null, null
                    ],
                    [null, null, null, null, null, null, null, null, null, null],
                    [null, null, null, null, null, null, null, null, null, null],
                    [null, null, null, null, null, null, null, null, null, { "label": "退出", "control": "dismiss" }]
                  ]
                }
              }
            }
          }
        }
        """

        let res = ProfileCodec.load(jsonc: jsonc, allowExternalCommands: true)
        #expect(res.errors.isEmpty)
        let profile = try #require(res.profile)

        // Page order applied cleanly: input -> system -> macros
        #expect(profile.virtualKeyboard.pages.map(\.id) == ["input", "system", "macros"])

        // System page patched r0c9 to runCommand & cleared r3c8 to empty, while keeping r0c0 (F1) intact
        let sysPage = try #require(profile.virtualKeyboard.pages.first { $0.id == "system" })
        #expect(sysPage.cell(row: 0, col: 0)?.label == "F1")
        #expect(sysPage.cell(row: 0, col: 9)?.label == "左窗")
        #expect(sysPage.cell(row: 3, col: 8)?.isEmpty == true)

        // Macros page automatically appended 5th shared modifier row (5x10)
        let macrosPage = try #require(profile.virtualKeyboard.pages.first { $0.id == "macros" })
        #expect(macrosPage.rows == 5)
        #expect(macrosPage.cols == 10)
        #expect(macrosPage.cell(row: 0, col: 0)?.kind == .action(.keyChord(KeyChord(modifiers: [.leftControl, .leftCommand], key: .f)), absorbsModifiers: false))
        #expect(macrosPage.cell(row: 3, col: 9)?.kind == .control(.dismiss))
        #expect(macrosPage.cell(row: 4, col: 0)?.kind == .control(.modifier(.leftOption)))

        // External command inside Virtual Keyboard cell is discovered by security scanner
        #expect(profile.externalCommands().count == 1)

        // Export & reload full pages round-trips 100% identically
        let exported = try ProfileCodec.exportJSON(profile: profile)
        let reloaded = ProfileCodec.load(jsonc: exported, allowExternalCommands: true)
        #expect(reloaded.errors.isEmpty)
        #expect(reloaded.profile == profile)
    }

    @Test("网格指针 levels 自定义 single / combo 拓扑解析、深校验与无损往返")
    func gridPointerLevelsSingleAndComboRoundTripAndValidation() throws {
        let jsonc = """
        {
          "schemaVersion": 1,
          "extends": "builtin:default",
          "tools": {
            "gridPointer": {
              "previewGroups": [2, 1],
              "levels": [
                {
                  "mode": "combo",
                  "stage0": { "rows": 1, "cols": 4, "keys": ["up", "right", "left", "down"], "labels": ["1", "2", "3", "4"] },
                  "stage1": { "rows": 4, "cols": 1, "keys": ["up", "right", "left", "down"], "labels": ["A", "B", "C", "D"] }
                },
                { "mode": "single", "rows": 2, "cols": 2, "keys": ["up", "right", "left", "down"], "labels": ["↑", "→", "←", "↓"] },
                { "rows": 2, "cols": 2, "keys": ["up", "right", "left", "down"], "labels": ["↑", "→", "←", "↓"] }
              ]
            }
          }
        }
        """

        let res = ProfileCodec.load(jsonc: jsonc)
        #expect(res.errors.isEmpty)
        let profile = try #require(res.profile)
        #expect(profile.gridPointer.levels.count == 3)
        if case .combo(let s0, let s1) = profile.gridPointer.levels[0] {
            #expect(s0.cols == 4 && s1.rows == 4)
        } else {
            Issue.record("Expected level 0 to be combo mode")
        }

        // Round-trip via exportJSON
        let exported = try ProfileCodec.exportJSON(profile: profile)
        let reloaded = ProfileCodec.load(jsonc: exported)
        #expect(reloaded.errors.isEmpty)
        #expect(reloaded.profile == profile)

        // Deep validation catches mismatched grid stage keys & invalid cell actions inside OSK
        let invalidToolJSONC = """
        {
          "extends": "builtin:default",
          "tools": {
            "gridPointer": {
              "levels": [
                { "rows": 2, "cols": 2, "keys": ["up", "up", "left"] }
              ]
            },
            "virtualKeyboard": {
              "pages": {
                "system": {
                  "cells": {
                    "r0c0": { "label": "坏跳转", "action": "layer:nonexistentLayer" }
                  }
                }
              }
            }
          }
        }
        """
        let badRes = ProfileCodec.load(jsonc: invalidToolJSONC)
        #expect(badRes.profile == nil)
        #expect(badRes.errors.contains { $0.path.contains("tools.gridPointer.levels[0]") })
        #expect(badRes.errors.contains { $0.path.contains("tools.virtualKeyboard.pages.system.cells.r0c0") })
    }

    @Test("删除内置层时自动裁剪继承的 appRules，且支持 prepend 叠加与 [] 关闭内置自动切层")
    func deletingBuiltinLayerPrunesInheritedAppRulesAndSupportsModes() throws {
        // 1. Deleting built-in `media` layer prunes inherited `media` appRule while keeping browser -> `tab`
        let pruneJSONC = """
        {
          "extends": "builtin:default",
          "layers": { "media": null }
        }
        """
        let pruneRes = ProfileCodec.load(jsonc: pruneJSONC)
        #expect(pruneRes.errors.isEmpty)
        let pruned = try #require(pruneRes.profile)
        #expect(pruned.keymap.layerOrder == [.window, .tab])
        #expect(pruned.keymap.appRules.count == 1)
        #expect(pruned.keymap.appRules.first?.layerID == .tab)

        // 2. `appRulesMode: "prepend"` puts user rule ahead of built-in browser/media rules
        let prependJSONC = """
        {
          "extends": "builtin:default",
          "appRulesMode": "prepend",
          "appRules": [
            { "bundleIDs": ["com.mitchellh.ghostty"], "layer": "tab" }
          ]
        }
        """
        let prependRes = ProfileCodec.load(jsonc: prependJSONC)
        #expect(prependRes.errors.isEmpty)
        let prepended = try #require(prependRes.profile)
        #expect(prepended.keymap.appRules.count == 3)
        #expect(prepended.keymap.appRules[0].bundleIDs == ["com.mitchellh.ghostty"])
        #expect(prepended.keymap.appRules[1].layerID == .tab)
        #expect(prepended.keymap.appRules[2].layerID == .media)

        // 3. Passing `"appRules": []` cleanly disables all built-in auto-switching
        let disableJSONC = """
        {
          "extends": "builtin:default",
          "appRules": []
        }
        """
        let disableRes = ProfileCodec.load(jsonc: disableJSONC)
        #expect(disableRes.errors.isEmpty)
        #expect(disableRes.profile?.keymap.appRules.isEmpty == true)
    }

    @Test("hud.pillPosition 默认底部，支持上下左右中 5 方位无损往返并校验非法值")
    func hudPillPositionDefaultsRoundTripAndValidation() throws {
        #expect(KeymoteProfile.builtinDefault().hud.pillPosition == .bottom)

        for pos in HUDPillPosition.allCases {
            let jsonc = """
            {
              "extends": "builtin:default",
              "hud": { "pillPosition": "\(pos.rawValue)" }
            }
            """
            let res = ProfileCodec.load(jsonc: jsonc)
            #expect(res.errors.isEmpty)
            let profile = try #require(res.profile)
            #expect(profile.hud.pillPosition == pos)

            let exported = try ProfileCodec.exportJSON(profile: profile)
            let reloaded = ProfileCodec.load(jsonc: exported)
            #expect(reloaded.errors.isEmpty)
            #expect(reloaded.profile == profile)
        }

        let badRes = ProfileCodec.load(jsonc: """
        {
          "extends": "builtin:default",
          "hud": { "pillPosition": "bottomLeft", "unknownOpt": true }
        }
        """)
        #expect(badRes.profile == nil)
        #expect(badRes.errors.contains { $0.path == "hud.pillPosition" })
        #expect(badRes.warnings.contains { $0.path == "hud.unknownOpt" })
    }

    @Test("ProfileJSONSchema 生成合法且包含全量核心与工具定义的 JSON Schema 文档")
    func jsonSchemaIsValidJSON() throws {
        let schemaText = ProfileJSONSchema.generateJSON()
        let data = Data(schemaText.utf8)
        let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(parsed?["$schema"] as? String == "https://json-schema.org/draft/2020-12/schema")
        let props = parsed?["properties"] as? [String: Any]
        #expect(props?["extends"] != nil)
        #expect(props?["layers"] != nil)
        #expect(props?["hud"] != nil)
        #expect(props?["tools"] != nil)
        let defs = parsed?["$defs"] as? [String: Any]
        #expect(defs?["HUDConfig"] != nil)
        #expect(defs?["Action"] != nil)
        #expect(defs?["KeyBehavior"] != nil)
        #expect(defs?["GridLevelSpec"] != nil)
        #expect(defs?["VirtualKeyboardCell"] != nil)
        #expect(defs?["VirtualKeyboardPagePatch"] != nil)
        #expect(defs?["AppSwitcherToolConfig"] != nil)
        let layerPatchProps = (defs?["LayerPatch"] as? [String: Any])?["properties"] as? [String: Any]
        #expect(layerPatchProps?["icon"] != nil)
    }

    @Test("KeymoteIconCatalog 分类唯一无冲突，且层与四大工具自定义名称/图标支持 JSONC 往返与引擎 HUD 投影")
    func iconCatalogAndCustomLayerToolIdentitiesRoundTrip() throws {
        // 1. Icon catalog invariants: 6 categories, non-empty unique symbols, zero chrome/tool collision
        #expect(KeymoteIconCategory.allCases.count == 6)
        let allSymbols = KeymoteIconCatalog.allCuratedSymbols
        #expect(allSymbols.count == 72)
        #expect(Set(allSymbols).count == allSymbols.count)
        #expect(KeymoteIconCatalog.Chrome.tools != KeymoteIconCatalog.defaultToolIcon(for: .toolPalette))
        #expect(KeymoteIconCatalog.defaultLayerIcon(for: .window) == "macwindow")
        #expect(KeymoteIconCatalog.defaultLayerIcon(for: .tab) == "rectangle.on.rectangle")
        #expect(KeymoteIconCatalog.defaultLayerIcon(for: .media) == "play.rectangle")
        #expect(KeymoteIconCatalog.defaultToolIcon(for: .gridPointer) == "viewfinder")
        #expect(KeymoteIconCatalog.defaultToolIcon(for: .virtualKeyboard) == "keyboard")
        #expect(KeymoteIconCatalog.defaultToolIcon(for: .toolPalette) == "square.grid.2x2")
        #expect(KeymoteIconCatalog.defaultToolIcon(for: .appSwitcher) == "rectangle.stack")

        // 2. JSONC custom layer icons & tool custom names/icons (all 4 tools incl. appSwitcher)
        let jsonc = """
        {
          "extends": "builtin:default",
          "layers": {
            "window": { "name": "工作台", "icon": "desktopcomputer" },
            "coding": { "name": "开发", "icon": "terminal", "bindings": { "power": { "tap": "cycleLayer:next" } } }
          },
          "tools": {
            "gridPointer": { "name": "准星", "icon": "scope" },
            "virtualKeyboard": { "name": "软键盘", "icon": "command" },
            "toolPalette": { "name": "快捷盘", "icon": "sparkles" },
            "appSwitcher": { "name": "切应用", "icon": "macwindow.on.rectangle", "repeatDelayMs": 200, "repeatIntervalMs": 85 }
          }
        }
        """
        let res = ProfileCodec.load(jsonc: jsonc)
        #expect(res.errors.isEmpty, "Unexpected errors: \(res.errors)")
        let profile = try #require(res.profile)

        #expect(profile.keymap.layers[.window]?.displayName == "工作台")
        #expect(profile.keymap.layers[.window]?.resolvedIcon == "desktopcomputer")
        #expect(profile.keymap.layers[LayerID("coding")]?.resolvedIcon == "terminal")
        #expect(profile.displayName(for: .gridPointer) == "准星")
        #expect(profile.iconName(for: .gridPointer) == "scope")
        #expect(profile.displayName(for: .virtualKeyboard) == "软键盘")
        #expect(profile.iconName(for: .virtualKeyboard) == "command")
        #expect(profile.displayName(for: .toolPalette) == "快捷盘")
        #expect(profile.iconName(for: .toolPalette) == "sparkles")
        #expect(profile.displayName(for: .appSwitcher) == "切应用")
        #expect(profile.iconName(for: .appSwitcher) == "macwindow.on.rectangle")
        #expect(profile.appSwitcher.repeatDelayMs == 200)
        #expect(profile.appSwitcher.repeatIntervalMs == 85)

        // 3. Engine HUDSnapshot reflects custom layer/tool icons & names (including Overview key summaries)
        let engine = KeymoteEngine(profile: profile)
        let hud = engine.hudSnapshot
        #expect(hud.activeLayerName == "工作台")
        #expect(hud.activeLayerIcon == "desktopcomputer")
        #expect(hud.availableLayers.first(where: { $0.id == .window })?.icon == "desktopcomputer")
        #expect(hud.availableLayers.first(where: { $0.id == .media })?.icon == "play.rectangle")
        #expect(hud.availableTools.first(where: { $0.id == .toolPalette })?.name == "快捷盘")
        #expect(hud.availableTools.first(where: { $0.id == .toolPalette })?.symbolName == "sparkles")
        #expect(hud.availableTools.first(where: { $0.id == .appSwitcher })?.name == "切应用")
        #expect(hud.availableTools.first(where: { $0.id == .appSwitcher })?.symbolName == "macwindow.on.rectangle")
        #expect(hud.keySummaries[.tv]?.doubleTapLabel == "快捷盘")
        #expect(hud.keySummaries[.tv]?.holdLabel == "切应用")
        #expect(hud.keySummaries[.ok]?.holdLabel == "准星")

        // 4. Lossless exportJSON round-trip
        let exported = try ProfileCodec.exportJSON(profile: profile)
        let reloaded = ProfileCodec.load(jsonc: exported)
        #expect(reloaded.errors.isEmpty)
        #expect(reloaded.profile == profile)
    }
}
