import Foundation

/// Out-of-the-box 3-layer default keymap (`Window` / `Tab` / `Media`) built purely from language-independent
/// `Codable` value models. Display names localize at presentation time so switching UI languages never pollutes
/// `config.jsonc` diffs in `ProfilePatchEncoder`.
public enum DefaultKeymap {
    /// Canonical language-independent names stored in built-in layers.
    public static func canonicalLayerName(for id: LayerID) -> String? {
        switch id {
        case .window: return "Window"
        case .tab: return "Tab"
        case .media: return "Media"
        default: return nil
        }
    }

    /// Dynamically localized default name for built-in layers.
    public static func localizedDefaultLayerName(for id: LayerID) -> String? {
        switch id {
        case .window: return L10n.tr("layer.window")
        case .tab: return L10n.tr("layer.tab")
        case .media: return L10n.tr("layer.media")
        default: return nil
        }
    }

    /// Resolves a layer's display name: built-in layers with untouched canonical names localize dynamically;
    /// any user-customized name passes through verbatim.
    public static func localizedLayerName(id: LayerID, rawName: String) -> String {
        if let canonical = canonicalLayerName(for: id), rawName == canonical,
           let localized = localizedDefaultLayerName(for: id) {
            return localized
        }
        return rawName
    }
    /// Mainstream macOS voice toggle chord: double-tap `Fn` (native macOS Dictation & WeType / Typeless default hands-free toggle).
    public static let defaultVoiceToggleChord = KeyChord(
        modifiers: [.fn],
        key: nil
    )

    /// Tap count for `defaultVoiceToggleChord` (`2` = double-tap `Fn`, avoiding single-tap `Fn` Emoji / IME popup on macOS).
    public static let defaultVoiceToggleTapCount = 2

    /// Mainstream macOS push-to-talk chord: hold `Fn` (WeType / Wispr Flow / Typeless default PTT).
    public static let defaultVoicePushToTalkChord = KeyChord(
        modifiers: [.fn],
        key: nil
    )

    /// Shared Power-key behavior copied into each independent layer at config-build time:
    /// tap -> cycle forward across `layerOrder` immediately on release (no double-tap wait),
    /// hold -> toggle full-screen Overview.
    public static let powerCycleBehavior = KeyBehavior(
        tap: .cycleLayer(step: 1),
        hold: .trigger(.toggleOverview),
        timing: TimingOverride(holdMs: 260)
    )

    /// Shared Voice-key behavior (short-tap toggle via `Fn×2` / double-tap cycle mic source / hold `Fn` push-to-talk),
    /// routed through `VoiceSessionCoordinator` for mic-source switching and optional RC003 ATVV audio.
    public static let voiceBehavior = KeyBehavior(
        tap: .voiceToggle(defaultVoiceToggleChord, tapCount: defaultVoiceToggleTapCount),
        doubleTap: .cycleVoiceMicSource,
        hold: .continuous(.voicePushToTalk(defaultVoicePushToTalkChord)),
        timing: TimingOverride(holdMs: 220, doubleTapWindowMs: 200)
    )

    /// Shared Menu-key global media playback behavior (next / previous / play-pause).
    public static let mediaPlaybackBehavior = KeyBehavior(
        tap: .mediaKey(.nextTrack),
        doubleTap: .mediaKey(.previousTrack),
        hold: .trigger(.mediaKey(.playPause)),
        timing: TimingOverride(holdMs: 260)
    )

    /// Shared OK-key pointer behavior (tap left click / double-tap Return / hold opens Grid Pointer).
    public static let okPointerBehavior = KeyBehavior(
        tap: .mouseClick(.left),
        doubleTap: .keyChord(KeyChord(key: .return)),
        hold: .trigger(.openTool(.gridPointer)),
        timing: TimingOverride(holdMs: 240)
    )

    /// Shared TV-key global tool anchor across all layers:
    /// tap -> built-in Virtual Keyboard,
    /// doubleTap -> built-in D-Pad Tool Palette,
    /// hold (≥ 220ms) -> built-in interactive native `⌘Tab` App Switcher.
    public static let tvToolAnchorBehavior = KeyBehavior(
        tap: .openTool(.virtualKeyboard),
        doubleTap: .openTool(.toolPalette),
        hold: .trigger(.openTool(.appSwitcher)),
        timing: TimingOverride(holdMs: 220, doubleTapWindowMs: 200)
    )

    /// Shared D-pad arrow tap + smooth 120Hz pointer hold bindings (used by Window & Tab layers).
    private static let dpadArrowPointerBindings: [KeyID: KeyBehavior] = [
        .up: KeyBehavior(
            tap: .keyChord(KeyChord(key: .upArrow)),
            hold: .continuous(.movePointer(.up)),
            timing: TimingOverride(holdMs: 180)
        ),
        .down: KeyBehavior(
            tap: .keyChord(KeyChord(key: .downArrow)),
            hold: .continuous(.movePointer(.down)),
            timing: TimingOverride(holdMs: 180)
        ),
        .left: KeyBehavior(
            tap: .keyChord(KeyChord(key: .leftArrow)),
            hold: .continuous(.movePointer(.left)),
            timing: TimingOverride(holdMs: 180)
        ),
        .right: KeyBehavior(
            tap: .keyChord(KeyChord(key: .rightArrow)),
            hold: .continuous(.movePointer(.right)),
            timing: TimingOverride(holdMs: 180)
        ),
    ]

    /// Temporary config-level placeholder keys that fall back to base-layer bindings
    /// inside built-in tools until a tool explicitly claims them (not a hard rule).
    /// Note: `.appSwitcher` intentionally excludes `.voice` so synthetic voice modifiers cannot disturb held `⌘`.
    public static let defaultToolFallbackKeys: [ToolID: Set<KeyID>] = [
        .gridPointer: [.power, .voice],
        .virtualKeyboard: [.power, .voice],
        .appSwitcher: [.power],
        .toolPalette: [.power, .voice],
    ]

    /// Mainstream macOS browsers that automatically enter the `tab` (`标签`) layer on app activation.
    public static let defaultBrowserBundleIDs: [String] = [
        "com.apple.Safari",           // Safari
        "com.google.Chrome",          // Google Chrome
        "company.thebrowser.Browser", // Arc
        "company.thebrowser.dia",     // Dia
        "com.microsoft.edgemac",      // Microsoft Edge
        "org.mozilla.firefox",        // Firefox
        "com.brave.Browser",          // Brave
        "com.vivaldi.Vivaldi",        // Vivaldi
        "com.operasoftware.Opera",    // Opera
        "com.kagi.kagimacOS",         // Orion
        "app.zen-browser.zen",        // Zen Browser
        "ai.perplexity.comet",        // Comet
    ]

    /// Mainstream macOS audio & video players that automatically enter the `media` (`影音`) layer on app activation.
    public static let defaultMediaBundleIDs: [String] = [
        "com.apple.Music",            // Apple Music
        "com.apple.TV",               // Apple TV
        "com.apple.podcasts",         // Apple Podcasts
        "com.apple.QuickTimePlayerX", // QuickTime Player
        "com.spotify.client",         // Spotify
        "com.colliderli.iina",        // IINA
        "org.videolan.vlc",           // VLC
        "com.firecore.infuse",        // Infuse
        "io.mpv",                     // mpv
        "com.netease.163music",       // 网易云音乐 (Mac App Store / 官方)
        "com.netease.cloudmusic",     // 网易云音乐 (部分版本)
        "com.tencent.QQMusicMac",     // QQ 音乐
        "com.bilibili.bilibiliPC",    // 哔哩哔哩
    ]

    /// Out-of-the-box one-shot app-entry rules (mainstream browsers -> `tab`, mainstream media apps -> `media`).
    public static let defaultAppRules: [AppLayerRule] = [
        AppLayerRule(bundleIDs: defaultBrowserBundleIDs, layerID: .tab),
        AppLayerRule(bundleIDs: defaultMediaBundleIDs, layerID: .media),
    ]

    public static func make() -> Keymap {
        // 1. 窗口层（底座层）：通用桌面光标与导航 + 原生 macOS 窗口/应用/桌面空间调度
        var windowBindings = dpadArrowPointerBindings
        windowBindings[.power] = powerCycleBehavior
        windowBindings[.ok] = okPointerBehavior
        windowBindings[.back] = KeyBehavior(
            tap: .keyChord(KeyChord(modifiers: [.leftCommand], key: .grave)),
            doubleTap: .os(.launchpad),
            hold: .trigger(.keyChord(KeyChord(modifiers: [.leftCommand], key: .q))),
            timing: TimingOverride(holdMs: 420)
        )
        windowBindings[.home] = KeyBehavior(
            tap: .keyChord(KeyChord(key: .escape)),
            doubleTap: .keyChord(KeyChord(modifiers: [.leftCommand], key: .h)),
            hold: .trigger(.os(.missionControl)),
            timing: TimingOverride(holdMs: 280)
        )
        windowBindings[.menu] = KeyBehavior(
            tap: .keyChord(KeyChord(modifiers: [.leftCommand], key: .tab)),
            doubleTap: .keyChord(KeyChord(modifiers: [.leftCommand, .leftShift], key: .tab)),
            hold: .trigger(.keyChord(KeyChord(modifiers: [.leftCommand], key: .space))),
            timing: TimingOverride(holdMs: 260)
        )
        windowBindings[.volUp] = KeyBehavior(
            tap: .keyChord(KeyChord(modifiers: [.leftControl], key: .leftArrow)),
            doubleTap: .os(.showDesktop),
            hold: .continuous(.smoothScroll(.up)),
            timing: TimingOverride(holdMs: 200)
        )
        windowBindings[.volDown] = KeyBehavior(
            tap: .keyChord(KeyChord(modifiers: [.leftControl], key: .rightArrow)),
            doubleTap: .os(.appExpose),
            hold: .continuous(.smoothScroll(.down)),
            timing: TimingOverride(holdMs: 200)
        )
        windowBindings[.voice] = voiceBehavior
        windowBindings[.tv] = tvToolAnchorBehavior

        let windowLayer = Layer(
            id: .window,
            name: "Window",
            accentHex: nil,
            bindings: windowBindings
        )

        // 2. Tab layer: browser / terminal / IDE / Finder multi-tab & document navigation
        var tabBindings = dpadArrowPointerBindings
        tabBindings[.power] = powerCycleBehavior
        tabBindings[.ok] = okPointerBehavior
        tabBindings[.back] = KeyBehavior(
            tap: .keyChord(KeyChord(modifiers: [.leftCommand, .leftShift], key: .leftBracket)),
            doubleTap: .keyChord(KeyChord(modifiers: [.leftCommand, .leftShift], key: .rightBracket)),
            hold: .trigger(.keyChord(KeyChord(modifiers: [.leftCommand], key: .w))),
            timing: TimingOverride(holdMs: 320)
        )
        tabBindings[.home] = KeyBehavior(
            tap: .keyChord(KeyChord(modifiers: [.leftCommand], key: .leftBracket)),
            doubleTap: .keyChord(KeyChord(modifiers: [.leftCommand], key: .rightBracket)),
            hold: .trigger(.keyChord(KeyChord(modifiers: [.leftCommand], key: .f))),
            timing: TimingOverride(holdMs: 280)
        )
        tabBindings[.menu] = KeyBehavior(
            tap: .keyChord(KeyChord(modifiers: [.leftCommand], key: .r)),
            doubleTap: .keyChord(KeyChord(modifiers: [.leftCommand], key: .t)),
            hold: .trigger(.keyChord(KeyChord(modifiers: [.leftCommand], key: .l))),
            timing: TimingOverride(holdMs: 260)
        )
        tabBindings[.volUp] = KeyBehavior(
            tap: .keyChord(KeyChord(key: .pageUp)),
            doubleTap: .keyChord(KeyChord(key: .home)),
            hold: .continuous(.smoothScroll(.up)),
            timing: TimingOverride(holdMs: 200)
        )
        tabBindings[.volDown] = KeyBehavior(
            tap: .keyChord(KeyChord(key: .pageDown)),
            doubleTap: .keyChord(KeyChord(key: .end)),
            hold: .continuous(.smoothScroll(.down)),
            timing: TimingOverride(holdMs: 200)
        )
        tabBindings[.voice] = voiceBehavior
        tabBindings[.tv] = tvToolAnchorBehavior

        let tabLayer = Layer(
            id: .tab,
            name: "Tab",
            accentHex: nil,
            bindings: tabBindings
        )

        // 3. Media layer: video, music, and presentation control
        let mediaLayer = Layer(
            id: .media,
            name: "Media",
            accentHex: nil,
            bindings: [
                .power: powerCycleBehavior,

                // Up / Down: player volume or episode list on tap; 120Hz smooth scroll on hold (e.g. comments/notes)
                .up: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .upArrow)),
                    hold: .continuous(.smoothScroll(.up)),
                    timing: TimingOverride(holdMs: 180)
                ),
                .down: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .downArrow)),
                    hold: .continuous(.smoothScroll(.down)),
                    timing: TimingOverride(holdMs: 180)
                ),

                // Left / Right: 0ms seek backward/forward (or slide prev/next) with smooth hold-repeat
                .left: KeyBehavior(
                    hold: .repeat(.keyChord(KeyChord(key: .leftArrow)), fireOnDown: true, delayMs: 240, intervalMs: 90)
                ),
                .right: KeyBehavior(
                    hold: .repeat(.keyChord(KeyChord(key: .rightArrow)), fireOnDown: true, delayMs: 240, intervalMs: 90)
                ),

                // OK: tap -> Space (play/pause / next slide), doubleTap -> F (fullscreen), hold -> Grid Pointer
                .ok: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .space)),
                    doubleTap: .keyChord(KeyChord(key: .f)),
                    hold: .trigger(.openTool(.gridPointer)),
                    timing: TimingOverride(holdMs: 240)
                ),

                // Back: tap -> Esc (exit fullscreen/overlay), doubleTap -> Cmd+[ (back), hold -> Cmd+W (close)
                .back: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .escape)),
                    doubleTap: .keyChord(KeyChord(modifiers: [.leftCommand], key: .leftBracket)),
                    hold: .trigger(.keyChord(KeyChord(modifiers: [.leftCommand], key: .w))),
                    timing: TimingOverride(holdMs: 320)
                ),

                // Home: tap -> M (player mute), doubleTap -> C (captions), hold -> system mute
                .home: KeyBehavior(
                    tap: .keyChord(KeyChord(key: .m)),
                    doubleTap: .keyChord(KeyChord(key: .c)),
                    hold: .trigger(.mediaKey(.mute)),
                    timing: TimingOverride(holdMs: 260)
                ),

                // Menu: global background media transport (next / previous / play-pause)
                .menu: mediaPlaybackBehavior,

                // Volume rocker: 0ms native macOS system volume up/down with hold-repeat (safe for rapid taps)
                .volUp: KeyBehavior(
                    hold: .repeat(.mediaKey(.volumeUp), fireOnDown: true, delayMs: 240, intervalMs: 80)
                ),
                .volDown: KeyBehavior(
                    hold: .repeat(.mediaKey(.volumeDown), fireOnDown: true, delayMs: 240, intervalMs: 80)
                ),

                // Voice & TV: consistent global anchors across layers
                .voice: voiceBehavior,
                .tv: tvToolAnchorBehavior,
            ]
        )

        return Keymap(
            schemaVersion: 1,
            timing: TimingConfig(),
            baseLayerID: .window,
            layerOrder: [.window, .tab, .media],
            layers: [
                .window: windowLayer,
                .tab: tabLayer,
                .media: mediaLayer,
            ],
            appRules: defaultAppRules
        )
    }
}
