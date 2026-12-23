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
    }

    @Test("全量 Action / HoldAction / ContinuousAction 往返无损")
    func allActionVariantsRoundTrip() throws {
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
                            tap: .keyChord(KeyChord(modifiers: [.leftControl, .leftShift, .leftCommand], key: nil)),
                            doubleTap: .activateApp(bundleID: "com.apple.Safari"),
                            hold: .continuous(.holdChord(KeyChord(modifiers: [.rightControl, .rightShift, .rightCommand], key: nil))),
                            timing: TimingOverride(holdMs: 210, doubleTapWindowMs: 200),
                            hudLabel: "语音"
                        ),
                        .up: KeyBehavior(hold: .continuous(.movePointer(.up, profile: PointerSpeedProfile(maxSpeedPtPerSec: 1500)))),
                        .volUp: KeyBehavior(hold: .continuous(.smoothScroll(.up, profile: ScrollSpeedProfile(invertDirection: true)))),
                        .ok: KeyBehavior(tap: .mouseClick(.left), hold: .trigger(.mouseClick(.right))),
                        .back: KeyBehavior(tap: .scrollStep(.down, pixels: 120), doubleTap: .systemAction(.missionControl), hold: .trigger(.resetAll)),
                        .menu: KeyBehavior(
                            tap: .pushTransient(LayerID("quick"), timeoutMs: 1400),
                            hold: .repeat(.systemMedia(.volumeUp), fireOnDown: true, delayMs: 200, intervalMs: 60)
                        ),
                        .home: KeyBehavior(tap: .runCommand(CommandSpec(executable: "/usr/local/bin/filmwmctl", arguments: ["focus", "left"], label: "左窗"))),
                        .power: KeyBehavior(tap: .cycleLayer(step: 1), doubleTap: .cycleLayer(step: -1), hold: .continuous(.peekWhichKeyCard)),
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
