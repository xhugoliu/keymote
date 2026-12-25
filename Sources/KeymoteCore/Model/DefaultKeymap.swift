import Foundation

/// v1 hardcoded default keymap built purely from `Codable` value models.
/// Editing bindings here takes seconds to rebuild while keeping runtime completely config-driven.
public enum DefaultKeymap {
    /// WeType (微信输入法) toggle dictation shortcut: `左⌃ 左⇧ 左⌘`
    public static let weTypeToggleVoiceChord = KeyChord(
        modifiers: [.leftControl, .leftShift, .leftCommand],
        key: nil
    )

    /// WeType (微信输入法) push-to-talk shortcut: `右⌃ 右⇧ 右⌘`
    public static let weTypePushToTalkChord = KeyChord(
        modifiers: [.rightControl, .rightShift, .rightCommand],
        key: nil
    )

    /// Shared Power-key behavior copied into each independent layer at config-build time:
    /// tap -> next layer, doubleTap -> previous layer, hold -> toggle full-screen Overview.
    public static let powerCycleBehavior = KeyBehavior(
        tap: .cycleLayer(step: 1),
        doubleTap: .cycleLayer(step: -1),
        hold: .trigger(.toggleOverview),
        timing: TimingOverride(holdMs: 260),
        hudLabel: "切层"
    )

    /// Shared Voice-key behavior (WeType short-tap toggle / hold push-to-talk),
    /// temporarily copied into placeholder layers & tools while unbound elsewhere.
    public static let voiceBehavior = KeyBehavior(
        tap: .keyChord(weTypeToggleVoiceChord),
        hold: .continuous(.holdChord(weTypePushToTalkChord)),
        timing: TimingOverride(holdMs: 220),
        hudLabel: "语音"
    )

    /// Temporary config-level placeholder keys that fall back to base-layer bindings
    /// inside built-in tools until a tool explicitly claims them (not a hard rule).
    public static let defaultToolFallbackKeys: [ToolID: Set<KeyID>] = [
        .gridPointer: [.power, .voice],
        .virtualKeyboard: [.power, .voice],
    ]

    public static func make() -> Keymap {
        let baseLayer = Layer(
            id: .base,
            name: "默认",
            accentHex: "#34C759",
            bindings: [
                // Power: tap cycles forward, doubleTap cycles backward across layers
                .power: powerCycleBehavior,

                // D-pad: tap -> arrow keys, hold (180ms) -> smooth continuous pointer movement
                .up: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .upArrow)),
                    hold: .continuous(.movePointer(.up)),
                    timing: TimingOverride(holdMs: 180),
                    hudLabel: "上/指针↑"
                ),
                .down: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .downArrow)),
                    hold: .continuous(.movePointer(.down)),
                    timing: TimingOverride(holdMs: 180),
                    hudLabel: "下/指针↓"
                ),
                .left: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .leftArrow)),
                    hold: .continuous(.movePointer(.left)),
                    timing: TimingOverride(holdMs: 180),
                    hudLabel: "左/指针←"
                ),
                .right: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .rightArrow)),
                    hold: .continuous(.movePointer(.right)),
                    timing: TimingOverride(holdMs: 180),
                    hudLabel: "右/指针→"
                ),

                // OK: tap -> left click, doubleTap -> Return, hold (240ms) -> open Grid Pointer right under thumb
                .ok: KeyBehavior(
                    tap: .mouseClick(.left),
                    doubleTap: .keyChord(KeyChord(key: .return)),
                    hold: .trigger(.openTool(.gridPointer)),
                    timing: TimingOverride(holdMs: 240),
                    hudLabel: "左键/回车"
                ),

                // Back: browser tab navigation & close tab
                .back: KeyBehavior(
                    tap: .keyChord(KeyChord(modifiers: [.leftControl], key: .tab)),
                    doubleTap: .keyChord(KeyChord(modifiers: [.leftControl, .leftShift], key: .tab)),
                    hold: .trigger(.keyChord(KeyChord(modifiers: [.leftCommand], key: .w))),
                    timing: TimingOverride(holdMs: 320),
                    hudLabel: "切标签"
                ),

                // Home: browser/navigation shortcuts + Mission Control
                .home: KeyBehavior(
                    tap: .keyChord(KeyChord(modifiers: [.leftControl, .leftOption], key: .n)),
                    doubleTap: .keyChord(KeyChord(modifiers: [.leftControl, .leftOption], key: .b)),
                    hold: .trigger(.systemAction(.missionControl)),
                    timing: TimingOverride(holdMs: 280),
                    hudLabel: "导航"
                ),

                // Menu: media playback controls (tap -> next track, doubleTap -> previous track, hold -> play/pause)
                .menu: KeyBehavior(
                    tap: .systemMedia(.nextTrack),
                    doubleTap: .systemMedia(.previousTrack),
                    hold: .trigger(.systemMedia(.playPause)),
                    timing: TimingOverride(holdMs: 260),
                    hudLabel: "媒体"
                ),

                // Volume rocker: tap -> PageUp/PageDown, doubleTap -> Home/End, hold -> smooth scroll
                .volUp: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .pageUp)),
                    doubleTap: .keyChord(KeyChord(key: .home)),
                    hold: .continuous(.smoothScroll(.up)),
                    timing: TimingOverride(holdMs: 200),
                    hudLabel: "上翻/滚"
                ),
                .volDown: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .pageDown)),
                    doubleTap: .keyChord(KeyChord(key: .end)),
                    hold: .continuous(.smoothScroll(.down)),
                    timing: TimingOverride(holdMs: 200),
                    hudLabel: "下翻/滚"
                ),

                // Voice: tap toggles WeType dictation; hold activates WeType PTT until release
                .voice: voiceBehavior,

                // TV: 0ms tap opens built-in Virtual Keyboard (short tap TV inside tool closes it; hold repositions)
                .tv: KeyBehavior(
                    tap: .openTool(.virtualKeyboard),
                    hudLabel: "虚拟键盘"
                ),
            ]
        )

        let layer2 = Layer(
            id: .layer2,
            name: "层 2",
            accentHex: "#0A84FF",
            bindings: [
                .power: powerCycleBehavior,
                .voice: voiceBehavior,
            ]
        )

        let layer3 = Layer(
            id: .layer3,
            name: "层 3",
            accentHex: "#FF9F0A",
            bindings: [
                .power: powerCycleBehavior,
                .voice: voiceBehavior,
            ]
        )

        return Keymap(
            schemaVersion: 1,
            timing: TimingConfig(),
            baseLayerID: .base,
            layerOrder: [.base, .layer2, .layer3],
            layers: [
                .base: baseLayer,
                .layer2: layer2,
                .layer3: layer3,
            ],
            appRules: []
        )
    }
}
