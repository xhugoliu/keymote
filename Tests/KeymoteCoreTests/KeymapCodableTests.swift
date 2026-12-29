import Foundation
import Testing
@testable import KeymoteCore

@Suite("Keymap Codable 序列化")
struct KeymapCodableTests {
    @Test("DefaultKeymap JSON 编码解码完全一致")
    func defaultKeymapJSONRoundTrip() throws {
        let original = DefaultKeymap.make()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(original)
        let decoded = try JSONDecoder().decode(Keymap.self, from: data)
        #expect(decoded == original)

        // Verify CodingKeyRepresentable encodes [LayerID: Layer] & [KeyID: KeyBehavior] as JSON objects (not arrays)
        let rawObj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let layersObj = rawObj?["layers"] as? [String: Any]
        let windowObj = layersObj?["window"] as? [String: Any]
        let bindingsObj = windowObj?["bindings"] as? [String: Any]
        #expect(layersObj?["window"] != nil)
        #expect(layersObj?["tab"] != nil)
        #expect(layersObj?["media"] != nil)
        #expect(bindingsObj?["power"] != nil)
    }

    @Test("全量 Action（engine / input / os / macro）与 HoldAction / ContinuousAction 往返无损")
    func allActionVariantsRoundTrip() throws {
        let mixedMacro = MacroAction(
            steps: [
                .os(.activateApp(bundleID: "com.apple.Safari")),
                .delay(ms: 80),
                .keyChord(KeyChord(modifiers: [.leftCommand], key: .l)),
                .os(.switchInputSource),
            ],
            defaultDelayMs: 20,
            label: "打开 Safari 聚焦地址栏"
        )
        #expect(Action.setLayer(.base).category == .engine)
        #expect(Action.keyChord(KeyChord(key: .a)).category == .input)
        #expect(Action.os(.switchInputSource).category == .os)
        #expect(Action.macro(mixedMacro).category == .macro)

        let keymap = Keymap(
            schemaVersion: 1,
            timing: TimingConfig(holdMs: 260, doubleTapWindowMs: 220),
            baseLayerID: .base,
            layers: [
                .base: Layer(
                    id: .base,
                    name: "全量校验",
                    accentHex: "#0A84FF",
                    bindings: [
                        .voice: KeyBehavior(
                            tap: .voiceToggle(KeyChord(modifiers: [.leftControl, .leftShift, .leftCommand], key: nil)),
                            doubleTap: .cycleVoiceMicSource,
                            hold: .continuous(.voicePushToTalk(KeyChord(modifiers: [.rightControl, .rightShift, .rightCommand], key: nil))),
                            timing: TimingOverride(holdMs: 210, doubleTapWindowMs: 200),
                            hudLabel: "语音"
                        ),
                        .up: KeyBehavior(hold: .continuous(.movePointer(.up, profile: PointerSpeedProfile(maxSpeedPtPerSec: 1500)))),
                        .volUp: KeyBehavior(hold: .continuous(.smoothScroll(.up, profile: ScrollSpeedProfile(invertDirection: true)))),
                        .ok: KeyBehavior(tap: .mouseClick(.left), hold: .trigger(.mouseClick(.right))),
                        .back: KeyBehavior(tap: .scrollStep(.down, pixels: 120), doubleTap: .os(.missionControl), hold: .trigger(.resetAll)),
                        .menu: KeyBehavior(
                            tap: .pushTransient(LayerID("quick"), timeoutMs: 1400),
                            doubleTap: .os(.switchInputSource),
                            hold: .repeat(.mediaKey(.volumeUp), fireOnDown: true, delayMs: 200, intervalMs: 60)
                        ),
                        .home: KeyBehavior(
                            tap: .os(.runCommand(CommandSpec(executable: "/usr/local/bin/filmwmctl", arguments: ["focus", "left"], label: "左窗"))),
                            doubleTap: .macro(mixedMacro)
                        ),
                        .power: KeyBehavior(tap: .cycleLayer(step: 1), doubleTap: .cycleLayer(step: -1), hold: .continuous(.peekOverview)),
                        .tv: KeyBehavior(tap: .openTool(.gridPointer)),
                    ]
                ),
            ],
            appRules: [
                AppLayerRule(bundleIDs: ["com.apple.Safari", "com.google.Chrome"], layerID: .base),
            ]
        )

        let data = try JSONEncoder().encode(keymap)
        let decoded = try JSONDecoder().decode(Keymap.self, from: data)
        #expect(decoded == keymap)
    }
}
