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
    /// tap -> cycle to next layer (no double-tap wait in the 2-layer default preset),
    /// hold -> toggle full-screen Overview.
    public static let powerCycleBehavior = KeyBehavior(
        tap: .cycleLayer(step: 1),
        hold: .trigger(.toggleOverview),
        timing: TimingOverride(holdMs: 260),
        hudLabel: "切层"
    )

    /// Shared Voice-key behavior (WeType short-tap toggle / double-tap cycle mic source / hold push-to-talk),
    /// routed through `VoiceSessionCoordinator` for mic-source switching and optional RC003 ATVV audio.
    public static let voiceBehavior = KeyBehavior(
        tap: .voiceToggle(weTypeToggleVoiceChord),
        doubleTap: .cycleVoiceMicSource,
        hold: .continuous(.voicePushToTalk(weTypePushToTalkChord)),
        timing: TimingOverride(holdMs: 220, doubleTapWindowMs: 200),
        hudLabel: "语音"
    )

    /// Shared Menu-key global media playback behavior (next / previous / play-pause).
    public static let mediaPlaybackBehavior = KeyBehavior(
        tap: .mediaKey(.nextTrack),
        doubleTap: .mediaKey(.previousTrack),
        hold: .trigger(.mediaKey(.playPause)),
        timing: TimingOverride(holdMs: 260),
        hudLabel: "媒体"
    )

    /// Shared TV-key entry into built-in Virtual Keyboard (0ms tap).
    public static let virtualKeyboardEntryBehavior = KeyBehavior(
        tap: .openTool(.virtualKeyboard),
        hudLabel: "虚拟键盘"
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
            accentHex: nil,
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
                    hold: .trigger(.os(.missionControl)),
                    timing: TimingOverride(holdMs: 280),
                    hudLabel: "导航"
                ),

                // Menu: global media playback controls (tap -> next track, doubleTap -> previous track, hold -> play/pause)
                .menu: mediaPlaybackBehavior,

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
                .tv: virtualKeyboardEntryBehavior,
            ]
        )

        let mediaLayer = Layer(
            id: .media,
            name: "影音",
            accentHex: nil,
            bindings: [
                // Power: tap returns to base layer immediately on release; hold opens full-screen Overview
                .power: powerCycleBehavior,

                // Up / Down: player volume or episode list on tap; 120Hz smooth scroll on hold (e.g. comments/notes)
                .up: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .upArrow)),
                    hold: .continuous(.smoothScroll(.up)),
                    timing: TimingOverride(holdMs: 180),
                    hudLabel: "上/上滚"
                ),
                .down: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .downArrow)),
                    hold: .continuous(.smoothScroll(.down)),
                    timing: TimingOverride(holdMs: 180),
                    hudLabel: "下/下滚"
                ),

                // Left / Right: 0ms seek backward/forward (or slide prev/next) with smooth hold-repeat
                .left: KeyBehavior(
                    hold: .repeat(.keyChord(KeyChord(key: .leftArrow)), fireOnDown: true, delayMs: 240, intervalMs: 90),
                    hudLabel: "快退"
                ),
                .right: KeyBehavior(
                    hold: .repeat(.keyChord(KeyChord(key: .rightArrow)), fireOnDown: true, delayMs: 240, intervalMs: 90),
                    hudLabel: "快进"
                ),

                // OK: tap -> Space (play/pause / next slide), doubleTap -> F (fullscreen), hold -> Grid Pointer
                .ok: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .space)),
                    doubleTap: .keyChord(KeyChord(key: .f)),
                    hold: .trigger(.openTool(.gridPointer)),
                    timing: TimingOverride(holdMs: 240),
                    hudLabel: "播停/全屏"
                ),

                // Back: tap -> Esc (exit fullscreen/overlay), doubleTap -> Cmd+[ (back), hold -> Cmd+W (close)
                .back: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .escape)),
                    doubleTap: .keyChord(KeyChord(modifiers: [.leftCommand], key: .leftBracket)),
                    hold: .trigger(.keyChord(KeyChord(modifiers: [.leftCommand], key: .w))),
                    timing: TimingOverride(holdMs: 320),
                    hudLabel: "退全屏/返回"
                ),

                // Home: tap -> M (player mute), doubleTap -> C (captions), hold -> system mute
                .home: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .m)),
                    doubleTap: .keyChord(KeyChord(key: .c)),
                    hold: .trigger(.mediaKey(.mute)),
                    timing: TimingOverride(holdMs: 260),
                    hudLabel: "静音/字幕"
                ),

                // Menu: global background media transport (next / previous / play-pause)
                .menu: mediaPlaybackBehavior,

                // Volume rocker: 0ms native macOS system volume up/down with hold-repeat (safe for rapid taps)
                .volUp: KeyBehavior(
                    hold: .repeat(.mediaKey(.volumeUp), fireOnDown: true, delayMs: 240, intervalMs: 80),
                    hudLabel: "音量+"
                ),
                .volDown: KeyBehavior(
                    hold: .repeat(.mediaKey(.volumeDown), fireOnDown: true, delayMs: 240, intervalMs: 80),
                    hudLabel: "音量-"
                ),

                // Voice & TV: consistent global anchors across layers
                .voice: voiceBehavior,
                .tv: virtualKeyboardEntryBehavior,
            ]
        )

        return Keymap(
            schemaVersion: 1,
            timing: TimingConfig(),
            baseLayerID: .base,
            layerOrder: [.base, .media],
            layers: [
                .base: baseLayer,
                .media: mediaLayer,
            ],
            appRules: []
        )
    }
}
