import Foundation
import KeymoteCore
import Testing

@Suite("ProfilePatchEncoder & Editing Helpers")
struct ProfilePatchAndEditingTests {
    @Test("Default profile produces minimal empty override patch and round-trips")
    func defaultProfileMinimalPatch() throws {
        let builtin = KeymoteProfile.builtinDefault()
        let patchJSON = try ProfilePatchEncoder.exportPatchJSON(profile: builtin)

        #expect(patchJSON.contains("\"extends\" : \"builtin:default\""))
        #expect(!patchJSON.contains("\"layers\""))
        #expect(!patchJSON.contains("\"appRules\""))
        #expect(!patchJSON.contains("\"tools\""))
        #expect(!patchJSON.contains("\"motion\""))

        let reloaded = ProfileCodec.load(jsonc: patchJSON)
        #expect(reloaded.isValid)
        #expect(reloaded.profile == builtin)
    }

    @Test("Global motion update migrates inherited keys while preserving per-key overrides and round-trips minimally")
    func globalMotionUpdateAndPatchRoundTrip() throws {
        var profile = KeymoteProfile.builtinDefault()

        // Customize one specific key's pointer curve to verify it stays frozen as a per-key override
        let customCurve = PointerSpeedProfile(
            initialNudgePt: 2,
            startSpeedPtPerSec: 150,
            maxSpeedPtPerSec: 900,
            rampDurationSec: 0.4,
            accelerationExponent: 1.2
        )
        profile.keymap.layers[.window]?.bindings[.up]?.hold = .continuous(.movePointer(.up, profile: customCurve))

        // Now update global motion
        var nextMotion = profile.motion
        nextMotion.pointer.maxSpeedPtPerSec = 1600
        nextMotion.scroll.invertDirection = true
        profile.updateGlobalMotion(nextMotion)

        // Window.down should follow the new global speed (1600), while Window.up preserves customCurve (900)
        if case .continuous(.movePointer(_, let downProfile)) = profile.keymap.layers[.window]?.bindings[.down]?.hold {
            #expect(downProfile.maxSpeedPtPerSec == 1600)
        } else {
            Issue.record("Expected window.down to remain continuous movePointer")
        }
        if case .continuous(.movePointer(_, let upProfile)) = profile.keymap.layers[.window]?.bindings[.up]?.hold {
            #expect(upProfile == customCurve)
        } else {
            Issue.record("Expected window.up to keep custom curve")
        }

        let patchJSON = try ProfilePatchEncoder.exportPatchJSON(profile: profile)
        #expect(patchJSON.contains("\"maxSpeedPtPerSec\" : 1600"))
        #expect(patchJSON.contains("\"invertDirection\" : true"))
        // Only the overridden key `.up` should appear in layers patch, NOT `.down` / `.left` / `.right`
        #expect(patchJSON.contains("\"up\""))
        #expect(!patchJSON.contains("\"down\""))

        let reloaded = ProfileCodec.load(jsonc: patchJSON)
        #expect(reloaded.isValid)
        #expect(reloaded.profile == profile)
    }

    @Test("Complex layer mutations, deleted built-in layer, custom key removal, appRules & OSK cell patch round-trip")
    func complexMutationsLosslessPatchRoundTrip() throws {
        var profile = KeymoteProfile.builtinDefault()

        // 1. Delete built-in media layer (cascading its appRule)
        let deleted = profile.deleteLayer(.media, cascadeCleanup: true)
        #expect(deleted)
        #expect(profile.keymap.layers[.media] == nil)

        // 2. Add a custom on-demand layer
        let customID = profile.nextAvailableLayerID(suggestedName: "Notes")
        profile.keymap.layers[customID] = Layer(
            id: customID,
            name: "笔记",
            bindings: [
                .ok: KeyBehavior(tap: .keyChord(KeyChord(key: .return))),
                .power: DefaultKeymap.powerCycleBehavior,
            ]
        )
        profile.keymap.appRules.insert(
            AppLayerRule(bundleIDs: ["com.apple.Notes"], layerID: customID),
            at: 0
        )

        // 3. Remove a single key on built-in window layer & change HUD pill position
        profile.keymap.layers[.window]?.bindings.removeValue(forKey: .menu)
        profile.hud.pillPosition = .top

        // 4. Customize 1 single cell on Virtual Keyboard page 0 (must survive GUI patch save losslessly!)
        var page0 = profile.virtualKeyboard.pages[0]
        var cells = page0.cells
        cells[0] = VirtualKeyboardCell(
            label: "自定义",
            kind: .action(.os(.showDesktop), absorbsModifiers: false)
        )
        page0 = VirtualKeyboardPageSpec(id: page0.id, name: page0.name, rows: page0.rows, cols: page0.cols, cells: cells)
        profile.virtualKeyboard.pages[0] = page0

        // 5. Modify one Grid Pointer option
        profile.gridPointer.showDiagonals = false

        let patchJSON = try ProfilePatchEncoder.exportPatchJSON(profile: profile)
        #expect(patchJSON.contains("\"media\" : null"))
        #expect(patchJSON.contains("\"menu\" : null"))
        #expect(patchJSON.contains("\"pillPosition\" : \"top\""))
        #expect(patchJSON.contains("\"r0c0\""))
        #expect(patchJSON.contains("\"showDiagonals\" : false"))

        let reloaded = ProfileCodec.load(jsonc: patchJSON)
        #expect(reloaded.isValid, "Reload errors: \(reloaded.errors)")
        #expect(reloaded.profile == profile)
    }

    @Test("Clearing appRules emits explicit empty array so built-in rules do not return on reload")
    func clearedAppRulesRoundTrip() throws {
        var profile = KeymoteProfile.builtinDefault()
        profile.keymap.appRules = []

        let patchJSON = try ProfilePatchEncoder.exportPatchJSON(profile: profile)
        #expect(patchJSON.contains("\"appRules\" : ["))

        let reloaded = ProfileCodec.load(jsonc: patchJSON)
        #expect(reloaded.isValid)
        #expect(reloaded.profile?.keymap.appRules.isEmpty == true)
    }

    @Test("Source metadata inspection detects comments, templates, extends:none, and appRulesMode")
    func sourceMetadataInspection() {
        let jsonc = """
        {
          // user comment
          "extends": "builtin:default",
          "templates": {
            "v": { "voice": { "tap": "voiceToggle:fn*2" } }
          },
          "appRulesMode": "prepend",
          "appRules": []
        }
        """
        let meta = ProfileCodec.inspectSourceMetadata(jsonc: jsonc)
        #expect(meta.hasComments)
        #expect(meta.hasTemplates)
        #expect(!meta.usesExtendsNone)
        #expect(meta.usesAppRulesMode)
        #expect(meta.requiresOverwriteNotice)

        let clean = """
        {
          "extends": "none",
          "schemaVersion": 1
        }
        """
        let cleanMeta = ProfileCodec.inspectSourceMetadata(jsonc: clean)
        #expect(!cleanMeta.hasComments)
        #expect(!cleanMeta.hasTemplates)
        #expect(cleanMeta.usesExtendsNone)
        #expect(!cleanMeta.requiresOverwriteNotice)
    }

    @Test("Layer rename and delete cascade references cleanly, and latencySummary explains 1KRO timing")
    func layerCascadeAndLatencySummary() {
        var profile = KeymoteProfile.builtinDefault()
        profile.keymap.layers[.window]?.bindings[.menu] = KeyBehavior(
            tap: .setLayer(.media),
            hold: .trigger(.pushTransient(.tab))
        )

        let refs = profile.referencesToLayer(.media)
        #expect(refs.count >= 2) // default app rule + window.menu tap

        profile.keymap.layers[.media]?.icon = "music.note"
        let renamed = profile.renameLayerID(from: .media, to: LayerID("cinema"))
        #expect(renamed)
        #expect(profile.keymap.layers[.media] == nil)
        #expect(profile.keymap.layers[LayerID("cinema")] != nil)
        #expect(profile.keymap.layers[LayerID("cinema")]?.icon == "music.note")
        #expect(profile.keymap.layers[.window]?.bindings[.menu]?.tap == .setLayer(LayerID("cinema")))
        #expect(profile.keymap.appRules.contains { $0.layerID == LayerID("cinema") })

        let timing = TimingConfig()
        #expect(KeyBehavior(tap: .mouseClick(.left)).latencySummary(globalTiming: timing).contains("0ms"))
        #expect(KeyBehavior(tap: .mouseClick(.left), doubleTap: .keyChord(KeyChord(key: .return))).latencySummary(globalTiming: timing).contains("230ms"))
        #expect(KeyBehavior(hold: .repeat(.mediaKey(.volumeUp), fireOnDown: true)).latencySummary(globalTiming: timing).contains("0ms"))
    }

    @Test("Grid Pointer visual editing helpers resize collision-free, compute resolution, and round-trip via ProfilePatchEncoder")
    func gridPointerEditingAndRoundTrip() throws {
        // Resize 2×2 stage to 3×3: existing 4 cells preserved by coordinate, new 5 cells get unique RC003 keys
        let quad = GridPointerConfig.defaultQuadStage
        let expanded = quad.resized(rows: 3, cols: 3)
        #expect(expanded.rows == 3 && expanded.cols == 3)
        #expect(expanded.keys.count == 9 && expanded.labels.count == 9)
        #expect(Set(expanded.keys).count == 9) // Zero duplicate keys
        #expect(expanded.keys[0] == .up && expanded.labels[0] == "↑")
        #expect(expanded.keys[1] == .right && expanded.labels[1] == "→")
        #expect(expanded.keys[3] == .left && expanded.labels[3] == "←")
        #expect(expanded.keys[4] == .down && expanded.labels[4] == "↓")

        // Verify presets and resolution math
        let defaultRes = GridPointerConfig.rc003Default().totalSubdivisionResolution
        #expect(defaultRes.cols == 64 && defaultRes.rows == 64)
        let fastRes = GridPointerConfig.fast4LevelPreset().totalSubdivisionResolution
        #expect(fastRes.cols == 16 && fastRes.rows == 16)
        let fineRes = GridPointerConfig.precision8LevelPreset().totalSubdivisionResolution
        #expect(fineRes.cols == 256 && fineRes.rows == 256)
        let comboRes = GridPointerConfig.combo4x4Preset().totalSubdivisionResolution
        #expect(comboRes.cols == 64 && comboRes.rows == 64)
        #expect(GridPointerConfig.balancedPreviewGroups(for: 6) == [3, 2, 1])
        #expect(GridPointerConfig.balancedPreviewGroups(for: 4) == [2, 2])
        #expect(GridPointerConfig.balancedPreviewGroups(for: 8) == [3, 3, 2])

        // Full Grid Pointer customization + fallback keys round-trip
        var profile = KeymoteProfile.builtinDefault()
        profile.gridPointer = GridPointerConfig.combo4x4Preset()
        profile.gridPointer.levels[0] = .single(expanded)
        profile.gridPointer.actionCycle = [.right, .left, .drag]
        profile.gridPointer.showGrid = false
        profile.gridPointer.cancelKey = .tv
        profile.gridPointer.nextActionAltKey = nil
        profile.gridPointer.directClickHoldCancelMs = 320
        profile.toolFallbackKeys[.gridPointer] = [.power]

        let diags = ProfileValidator.validate(profile: profile)
        #expect(diags.filter { $0.severity == .error }.isEmpty, "Unexpected validation errors: \(diags)")

        let patchJSON = try ProfilePatchEncoder.exportPatchJSON(profile: profile)
        let reloaded = ProfileCodec.load(jsonc: patchJSON)
        #expect(reloaded.isValid, "Reload errors: \(reloaded.errors)")
        #expect(reloaded.profile == profile)
    }

    @Test("Virtual Keyboard visual editing helpers resize, update cells, clamp cursor, preserve canonical names, and round-trip")
    func virtualKeyboardEditingAndRoundTrip() throws {
        var profile = KeymoteProfile.builtinDefault()

        // 1. Canonical localization round-trip produces zero spurious diffs in zh-Hans
        L10n.withLanguage(.zhHans) {
            let inputDisplay = profile.virtualKeyboard.pages[0].displayName
            #expect(inputDisplay == "输入")
            #expect(VirtualKeyboardLocalization.canonicalPageNameIfMatchingDefault(id: "input", displayInput: "输入") == "Type")
            #expect(VirtualKeyboardLocalization.canonicalPageNameIfMatchingDefault(id: "input", displayInput: "打字") == "打字")
            let copyKind: VirtualKeyboardKeyKind = .action(.keyChord(KeyChord(modifiers: [.leftCommand], key: .c)), absorbsModifiers: true)
            #expect(VirtualKeyboardLocalization.canonicalCellLabelIfMatchingDefault("复制", kind: copyKind) == "Copy")
            #expect(VirtualKeyboardLocalization.canonicalCellLabelIfMatchingDefault("拷贝", kind: copyKind) == "拷贝")
        }

        // 2. Resize built-in page 0 ("input") to 4×10 and apply shared modifier row
        let resizedInput = profile.virtualKeyboard.pages[0]
            .resized(rows: 4, cols: 10)
            .applyingSharedModifierRow()
            .updatingCell(
                row: 0,
                col: 0,
                to: VirtualKeyboardCell(
                    label: "MC",
                    chineseLabel: "调度",
                    kind: .action(.os(.missionControl), absorbsModifiers: false)
                )
            )
        profile.virtualKeyboard.pages[0] = resizedInput
        profile.virtualKeyboard.initialRow = 9 // Intentionally out of range before clamp
        profile.virtualKeyboard.initialCol = 12
        profile.virtualKeyboard.clampInitialCursor()
        #expect(profile.virtualKeyboard.initialRow == 3)
        #expect(profile.virtualKeyboard.initialCol == 9)

        // 3. Add a custom page, reorder pages, delete a built-in page, and edit dock/timing/keys
        let customPageID = profile.virtualKeyboard.nextAvailablePageID(suggestedName: "Dev Tools")
        #expect(customPageID == "dev_tools")
        var customPage = VirtualKeyboardPageSpec(
            id: customPageID,
            name: "Dev Tools",
            rows: 2,
            cols: 4,
            cells: Array(repeating: .empty, count: 8)
        )
        customPage = customPage.updatingCell(row: 0, col: 0, to: .shortcut("Build", modifiers: [.leftCommand], key: .b))
        customPage = customPage.updatingCell(row: 1, col: 3, to: .control("Exit", .dismiss))
        profile.virtualKeyboard.pages.append(customPage)
        profile.virtualKeyboard.pages.removeAll { $0.id == "keypad" }
        profile.virtualKeyboard.pages.swapAt(0, 1)
        profile.virtualKeyboard.clampInitialCursor()
        profile.virtualKeyboard.initialDockPosition = .right
        profile.virtualKeyboard.directionHoldJumpMs = 180
        profile.virtualKeyboard.backHoldModifier = .rightOption
        profile.toolFallbackKeys[.virtualKeyboard] = [.power, .voice, .menu]
        profile.toolFallbackKeys[.appSwitcher] = [.power, .menu]

        let diags = ProfileValidator.validate(profile: profile)
        #expect(diags.filter { $0.severity == .error }.isEmpty, "Unexpected validation errors: \(diags)")

        let patchJSON = try ProfilePatchEncoder.exportPatchJSON(profile: profile)
        #expect(patchJSON.contains("\"keypad\" : null"))
        #expect(patchJSON.contains("\"dev_tools\""))
        #expect(patchJSON.contains("\"pageOrder\""))
        #expect(patchJSON.contains("\"initialDockPosition\" : \"right\""))

        let reloaded = ProfileCodec.load(jsonc: patchJSON)
        #expect(reloaded.isValid, "Reload errors: \(reloaded.errors)")
        #expect(reloaded.profile == profile)
    }

    @Test("Layer & Tool custom name/icon mutations produce minimal diffs and normalize defaults back to nil")
    func layerAndToolIdentityMinimalDiffAndNormalization() throws {
        var profile = KeymoteProfile.builtinDefault()

        // Setting defaults normalizes back to nil (zero diff!)
        L10n.withLanguage(.zhHans) {
            profile.setToolName("工具盘", for: .toolPalette)
            profile.setToolIcon("square.grid.2x2", for: .toolPalette)
            #expect(profile.customToolName(for: .toolPalette) == nil)
            #expect(profile.customToolIcon(for: .toolPalette) == nil)
        }
        #expect(KeymoteIconCatalog.normalizedCustomIcon("macwindow", defaultIcon: KeymoteIconCatalog.defaultLayerIcon(for: .window)) == nil)

        // Setting custom overrides writes minimal diff and round-trips losslessly
        profile.keymap.layers[.tab]?.icon = "safari"
        profile.setToolName("快速面板", for: .toolPalette)
        profile.setToolIcon("sparkles", for: .toolPalette)
        profile.setToolName("窗口切换", for: .appSwitcher)
        profile.setToolIcon("macwindow.on.rectangle", for: .appSwitcher)

        let patchJSON = try ProfilePatchEncoder.exportPatchJSON(profile: profile)
        #expect(patchJSON.contains("\"icon\" : \"safari\""))
        #expect(patchJSON.contains("\"name\" : \"快速面板\""))
        #expect(patchJSON.contains("\"icon\" : \"sparkles\""))
        #expect(patchJSON.contains("\"appSwitcher\""))

        let reloaded = ProfileCodec.load(jsonc: patchJSON)
        #expect(reloaded.isValid, "Reload errors: \(reloaded.errors)")
        #expect(reloaded.profile == profile)
    }
}
