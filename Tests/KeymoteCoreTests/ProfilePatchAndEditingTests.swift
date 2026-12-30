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
                .ok: KeyBehavior(tap: .keyChord(KeyChord(key: .return)), hudLabel: "回车"),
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

        let renamed = profile.renameLayerID(from: .media, to: LayerID("cinema"))
        #expect(renamed)
        #expect(profile.keymap.layers[.media] == nil)
        #expect(profile.keymap.layers[LayerID("cinema")] != nil)
        #expect(profile.keymap.layers[.window]?.bindings[.menu]?.tap == .setLayer(LayerID("cinema")))
        #expect(profile.keymap.appRules.contains { $0.layerID == LayerID("cinema") })

        let timing = TimingConfig()
        #expect(KeyBehavior(tap: .mouseClick(.left)).latencySummary(globalTiming: timing).contains("0ms"))
        #expect(KeyBehavior(tap: .mouseClick(.left), doubleTap: .keyChord(KeyChord(key: .return))).latencySummary(globalTiming: timing).contains("230ms"))
        #expect(KeyBehavior(hold: .repeat(.mediaKey(.volumeUp), fireOnDown: true)).latencySummary(globalTiming: timing).contains("0ms"))
    }
}
