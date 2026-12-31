import Foundation

/// Language-independent localization resolver for built-in Tool Palette page names and action card titles.
/// Built-in presets store canonical English identifiers/titles so `ProfilePatchEncoder` stays deterministic
/// across UI languages; user-customized names always pass through verbatim.
public enum ToolPaletteLocalization {
    private static let canonicalPageInfo: [String: (canonical: String, l10nKey: String)] = [
        "system": ("System", "palette.page.system"),
        "window": ("Window", "palette.page.window"),
        "apps": ("Apps", "palette.page.apps"),
        "audio": ("Audio & IME", "palette.page.audio"),
    ]

    private static let canonicalItemTitleKeys: [String: String] = [
        "Mission Control": "palette.item.missionControl",
        "Show Desktop": "palette.item.showDesktop",
        "App Exposé": "palette.item.appExpose",
        "Screenshot": "palette.item.screenshot",
        "Spotlight": "palette.item.spotlight",
        "Lock Screen": "palette.item.lockScreen",
        "Left Space": "palette.item.leftSpace",
        "Right Space": "palette.item.rightSpace",
        "Next Window": "palette.item.nextWindow",
        "Hide App": "palette.item.hideApp",
        "Fullscreen": "palette.item.fullscreen",
        "Force Quit": "palette.item.forceQuit",
        "Finder": "palette.item.finder",
        "Safari": "palette.item.safari",
        "Terminal": "palette.item.terminal",
        "Notes": "palette.item.notes",
        "Music": "palette.item.music",
        "System Settings": "palette.item.systemSettings",
        "Vol -": "palette.item.volDown",
        "Mute": "palette.item.mute",
        "Vol +": "palette.item.volUp",
        "Bright -": "palette.item.brightDown",
        "Bright +": "palette.item.brightUp",
        "Cycle Mic": "palette.item.cycleMic",
        "Switch IME": "palette.item.switchIME",
        "Play / Pause": "palette.item.playPause",
        "Launchpad": "palette.item.launchpad",
    ]

    public static func displayPageName(id: String, rawName: String) -> String {
        if let info = canonicalPageInfo[id], rawName == info.canonical {
            return L10n.tr(info.l10nKey)
        }
        return rawName
    }

    public static func canonicalPageNameIfMatchingDefault(id: String, displayInput: String) -> String {
        if let info = canonicalPageInfo[id], displayInput == L10n.tr(info.l10nKey) {
            return info.canonical
        }
        return displayInput
    }

    public static func displayItemTitle(_ rawTitle: String) -> String {
        if let key = canonicalItemTitleKeys[rawTitle] {
            return L10n.tr(key)
        }
        return rawTitle
    }

    public static func canonicalItemTitleIfMatchingDefault(_ displayInput: String) -> String {
        for (canonical, l10nKey) in canonicalItemTitleKeys {
            if L10n.tr(l10nKey) == displayInput {
                return canonical
            }
        }
        return displayInput
    }
}

/// One actionable card inside a D-Pad Tool Palette page.
public struct ToolPaletteItem: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var subtitle: String?
    public var symbolName: String?
    public var action: Action
    public var dismissAfterTrigger: Bool

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        symbolName: String? = nil,
        action: Action,
        dismissAfterTrigger: Bool = true
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbolName = symbolName
        self.action = action
        self.dismissAfterTrigger = dismissAfterTrigger
    }

    public var displayTitle: String {
        ToolPaletteLocalization.displayItemTitle(title)
    }

    /// Short caption shown below the card title: explicit subtitle when provided, otherwise derived from `action`.
    public var displaySubtitle: String {
        if let subtitle, !subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return subtitle
        }
        return action.defaultHUDLabel
    }

    /// Resolved SF Symbol name for rendering inside cards when no custom symbol is specified.
    public var resolvedSymbolName: String {
        if let symbolName, !symbolName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return symbolName
        }
        switch action {
        case .input(let inp):
            switch inp {
            case .keyChord: return "command"
            case .mouseClick: return "cursorarrow.click"
            case .scrollStep: return "arrow.up.arrow.down"
            case .mediaKey(let m):
                switch m {
                case .volumeUp: return "speaker.wave.3"
                case .volumeDown: return "speaker.wave.1"
                case .mute: return "speaker.slash"
                case .brightnessUp: return "sun.max"
                case .brightnessDown: return "sun.min"
                case .playPause: return "playpause"
                case .nextTrack: return "forward.end"
                case .previousTrack: return "backward.end"
                }
            }
        case .os(let os):
            switch os {
            case .missionControl: return "rectangle.3.group"
            case .showDesktop: return "menubar.dock.rectangle"
            case .appExpose: return "macwindow.on.rectangle"
            case .launchpad: return "square.grid.3x3"
            case .screenshotToolbar: return "camera.viewfinder"
            case .switchInputSource: return "globe"
            case .voiceToggle, .cycleVoiceMicSource, .setVoiceMicSource: return "mic"
            case .activateApp: return "app.dashed"
            case .runCommand: return "terminal"
            }
        case .engine(let eng):
            switch eng {
            case .openTool(.gridPointer): return "viewfinder"
            case .openTool(.virtualKeyboard): return "keyboard"
            case .openTool(.appSwitcher): return "rectangle.stack"
            case .openTool(.toolPalette): return "square.grid.2x2"
            case .toggleOverview: return "rectangle.grid.1x2"
            default: return "square.stack.3d.up"
            }
        case .macro:
            return "bolt.horizontal"
        }
    }
}

/// One categorized card page inside the built-in D-Pad Tool Palette.
public struct ToolPalettePageSpec: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var columns: Int
    public var items: [ToolPaletteItem]

    public init(id: String, name: String, columns: Int = 3, items: [ToolPaletteItem]) {
        self.id = id
        self.name = name
        self.columns = max(1, min(columns, 5))
        self.items = items
    }

    public var displayName: String {
        ToolPaletteLocalization.displayPageName(id: id, rawName: name)
    }

    public var rowCount: Int {
        guard !items.isEmpty else { return 0 }
        let safeCols = max(1, columns)
        return (items.count + safeCols - 1) / safeCols
    }
}

/// Complete declarative configuration for the built-in D-Pad Tool Palette (`ToolID.toolPalette`).
public struct ToolPaletteConfig: Codable, Equatable, Sendable {
    public var name: String?
    public var icon: String?
    public var pages: [ToolPalettePageSpec]
    public var rememberLastSelection: Bool
    public var confirmKey: KeyID
    public var keepOpenTriggerKey: KeyID?
    public var closeKey: KeyID
    public var altCloseKey: KeyID?
    public var prevPageKey: KeyID
    public var nextPageKey: KeyID
    public var nextMonitorKey: KeyID
    public var repeatDelayMs: Int
    public var repeatIntervalMs: Int

    public var displayName: String {
        if let custom = name?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return ToolID.toolPalette.displayName
    }

    public var resolvedIcon: String {
        if let custom = icon?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return KeymoteIconCatalog.defaultToolIcon(for: .toolPalette)
    }

    public init(
        name: String? = nil,
        icon: String? = nil,
        pages: [ToolPalettePageSpec],
        rememberLastSelection: Bool = true,
        confirmKey: KeyID = .ok,
        keepOpenTriggerKey: KeyID? = .home,
        closeKey: KeyID = .back,
        altCloseKey: KeyID? = .tv,
        prevPageKey: KeyID = .volUp,
        nextPageKey: KeyID = .volDown,
        nextMonitorKey: KeyID = .menu,
        repeatDelayMs: Int = 280,
        repeatIntervalMs: Int = 95
    ) {
        self.name = name
        self.icon = icon
        self.pages = pages
        self.rememberLastSelection = rememberLastSelection
        self.confirmKey = confirmKey
        self.keepOpenTriggerKey = keepOpenTriggerKey
        self.closeKey = closeKey
        self.altCloseKey = altCloseKey
        self.prevPageKey = prevPageKey
        self.nextPageKey = nextPageKey
        self.nextMonitorKey = nextMonitorKey
        self.repeatDelayMs = max(1, repeatDelayMs)
        self.repeatIntervalMs = max(1, repeatIntervalMs)
    }

    /// Out-of-the-box 4-page D-Pad Tool Palette (`System / Window / Apps / Audio & IME`).
    /// Canonical English labels are stored and dynamically localized at display time.
    public static func rc003Default() -> ToolPaletteConfig {
        let systemPage = ToolPalettePageSpec(
            id: "system",
            name: "System",
            columns: 3,
            items: [
                ToolPaletteItem(
                    id: "mission_control",
                    title: "Mission Control",
                    symbolName: "rectangle.3.group",
                    action: .os(.missionControl),
                    dismissAfterTrigger: true
                ),
                ToolPaletteItem(
                    id: "show_desktop",
                    title: "Show Desktop",
                    symbolName: "menubar.dock.rectangle",
                    action: .os(.showDesktop),
                    dismissAfterTrigger: true
                ),
                ToolPaletteItem(
                    id: "app_expose",
                    title: "App Exposé",
                    symbolName: "macwindow.on.rectangle",
                    action: .os(.appExpose),
                    dismissAfterTrigger: true
                ),
                ToolPaletteItem(
                    id: "screenshot",
                    title: "Screenshot",
                    symbolName: "camera.viewfinder",
                    action: .os(.screenshotToolbar),
                    dismissAfterTrigger: true
                ),
                ToolPaletteItem(
                    id: "spotlight",
                    title: "Spotlight",
                    symbolName: "magnifyingglass",
                    action: .keyChord(KeyChord(modifiers: [.leftCommand], key: .space)),
                    dismissAfterTrigger: true
                ),
                ToolPaletteItem(
                    id: "lock_screen",
                    title: "Lock Screen",
                    symbolName: "lock",
                    action: .keyChord(KeyChord(modifiers: [.leftControl, .leftCommand], key: .q)),
                    dismissAfterTrigger: true
                ),
            ]
        )

        let windowPage = ToolPalettePageSpec(
            id: "window",
            name: "Window",
            columns: 3,
            items: [
                ToolPaletteItem(
                    id: "left_space",
                    title: "Left Space",
                    symbolName: "arrow.left.square",
                    action: .keyChord(KeyChord(modifiers: [.leftControl], key: .leftArrow)),
                    dismissAfterTrigger: false
                ),
                ToolPaletteItem(
                    id: "right_space",
                    title: "Right Space",
                    symbolName: "arrow.right.square",
                    action: .keyChord(KeyChord(modifiers: [.leftControl], key: .rightArrow)),
                    dismissAfterTrigger: false
                ),
                ToolPaletteItem(
                    id: "next_window",
                    title: "Next Window",
                    symbolName: "macwindow.on.rectangle",
                    action: .keyChord(KeyChord(modifiers: [.leftCommand], key: .grave)),
                    dismissAfterTrigger: false
                ),
                ToolPaletteItem(
                    id: "hide_app",
                    title: "Hide App",
                    symbolName: "eye.slash",
                    action: .keyChord(KeyChord(modifiers: [.leftCommand], key: .h)),
                    dismissAfterTrigger: true
                ),
                ToolPaletteItem(
                    id: "fullscreen",
                    title: "Fullscreen",
                    symbolName: "arrow.up.left.and.arrow.down.right",
                    action: .keyChord(KeyChord(modifiers: [.leftControl, .leftCommand], key: .f)),
                    dismissAfterTrigger: true
                ),
                ToolPaletteItem(
                    id: "force_quit",
                    title: "Force Quit",
                    symbolName: "xmark.octagon",
                    action: .keyChord(KeyChord(modifiers: [.leftOption, .leftCommand], key: .escape)),
                    dismissAfterTrigger: true
                ),
            ]
        )

        let appsPage = ToolPalettePageSpec(
            id: "apps",
            name: "Apps",
            columns: 3,
            items: [
                ToolPaletteItem(
                    id: "finder",
                    title: "Finder",
                    subtitle: "Finder",
                    symbolName: "folder",
                    action: .os(.activateApp(bundleID: "com.apple.finder")),
                    dismissAfterTrigger: true
                ),
                ToolPaletteItem(
                    id: "safari",
                    title: "Safari",
                    subtitle: "Browser",
                    symbolName: "safari",
                    action: .os(.activateApp(bundleID: "com.apple.Safari")),
                    dismissAfterTrigger: true
                ),
                ToolPaletteItem(
                    id: "terminal",
                    title: "Terminal",
                    subtitle: "CLI",
                    symbolName: "terminal",
                    action: .os(.activateApp(bundleID: "com.apple.Terminal")),
                    dismissAfterTrigger: true
                ),
                ToolPaletteItem(
                    id: "notes",
                    title: "Notes",
                    subtitle: "Notes",
                    symbolName: "note.text",
                    action: .os(.activateApp(bundleID: "com.apple.Notes")),
                    dismissAfterTrigger: true
                ),
                ToolPaletteItem(
                    id: "music",
                    title: "Music",
                    subtitle: "Audio",
                    symbolName: "music.note",
                    action: .os(.activateApp(bundleID: "com.apple.Music")),
                    dismissAfterTrigger: true
                ),
                ToolPaletteItem(
                    id: "system_settings",
                    title: "System Settings",
                    subtitle: "macOS",
                    symbolName: "gearshape",
                    action: .os(.activateApp(bundleID: "com.apple.systempreferences")),
                    dismissAfterTrigger: true
                ),
            ]
        )

        let audioPage = ToolPalettePageSpec(
            id: "audio",
            name: "Audio & IME",
            columns: 3,
            items: [
                ToolPaletteItem(
                    id: "vol_down",
                    title: "Vol -",
                    symbolName: "speaker.wave.1",
                    action: .mediaKey(.volumeDown),
                    dismissAfterTrigger: false
                ),
                ToolPaletteItem(
                    id: "mute",
                    title: "Mute",
                    symbolName: "speaker.slash",
                    action: .mediaKey(.mute),
                    dismissAfterTrigger: false
                ),
                ToolPaletteItem(
                    id: "vol_up",
                    title: "Vol +",
                    symbolName: "speaker.wave.3",
                    action: .mediaKey(.volumeUp),
                    dismissAfterTrigger: false
                ),
                ToolPaletteItem(
                    id: "bright_down",
                    title: "Bright -",
                    symbolName: "sun.min",
                    action: .mediaKey(.brightnessDown),
                    dismissAfterTrigger: false
                ),
                ToolPaletteItem(
                    id: "bright_up",
                    title: "Bright +",
                    symbolName: "sun.max",
                    action: .mediaKey(.brightnessUp),
                    dismissAfterTrigger: false
                ),
                ToolPaletteItem(
                    id: "cycle_mic",
                    title: "Cycle Mic",
                    symbolName: "mic",
                    action: .os(.cycleVoiceMicSource),
                    dismissAfterTrigger: false
                ),
                ToolPaletteItem(
                    id: "switch_ime",
                    title: "Switch IME",
                    symbolName: "globe",
                    action: .os(.switchInputSource),
                    dismissAfterTrigger: false
                ),
                ToolPaletteItem(
                    id: "play_pause",
                    title: "Play / Pause",
                    symbolName: "playpause",
                    action: .mediaKey(.playPause),
                    dismissAfterTrigger: false
                ),
                ToolPaletteItem(
                    id: "launchpad",
                    title: "Launchpad",
                    symbolName: "square.grid.3x3",
                    action: .os(.launchpad),
                    dismissAfterTrigger: true
                ),
            ]
        )

        return ToolPaletteConfig(pages: [systemPage, windowPage, appsPage, audioPage])
    }

    /// Generates a 13-key reference summary for the unified full-screen Overview (`总览`).
    public func keymapReference() -> HUDToolReference {
        var slots: [KeyID: HUDKeySlotSummary] = [:]

        func setSlot(
            _ key: KeyID,
            primary: String,
            tap: String? = nil,
            hold: String? = nil,
            holdMode: HUDHoldMode? = nil,
            holdMs: Int? = nil
        ) {
            slots[key] = HUDKeySlotSummary(
                key: key,
                primaryLabel: primary,
                secondaryLabel: hold.map { L10n.tr("behavior.secondaryHold", $0) },
                tapLabel: tap,
                doubleTapLabel: nil,
                holdLabel: hold,
                holdMode: holdMode,
                holdMs: holdMs,
                isPressed: false
            )
        }

        setSlot(.up, primary: L10n.tr("palette.ref.moveUp"), tap: L10n.tr("palette.ref.moveUp"))
        setSlot(.down, primary: L10n.tr("palette.ref.moveDown"), tap: L10n.tr("palette.ref.moveDown"))
        setSlot(.left, primary: L10n.tr("palette.ref.moveLeft"), tap: L10n.tr("palette.ref.moveLeft"))
        setSlot(.right, primary: L10n.tr("palette.ref.moveRight"), tap: L10n.tr("palette.ref.moveRight"))
        setSlot(
            confirmKey,
            primary: L10n.tr("palette.ref.run"),
            tap: L10n.tr("palette.ref.runTap"),
            hold: L10n.tr("palette.ref.runHold"),
            holdMode: .repeat,
            holdMs: repeatDelayMs
        )
        if let keepKey = keepOpenTriggerKey {
            setSlot(keepKey, primary: L10n.tr("palette.ref.runKeepOpen"), tap: L10n.tr("palette.ref.runKeepOpen"))
        }
        setSlot(closeKey, primary: L10n.tr("palette.ref.close"), tap: L10n.tr("palette.ref.close"))
        if let altClose = altCloseKey {
            setSlot(altClose, primary: L10n.tr("palette.ref.close"), tap: L10n.tr("palette.ref.close"))
        }
        setSlot(prevPageKey, primary: L10n.tr("palette.ref.prevPage"), tap: L10n.tr("palette.ref.prevPage"))
        setSlot(nextPageKey, primary: L10n.tr("palette.ref.nextPage"), tap: L10n.tr("palette.ref.nextPage"))
        setSlot(nextMonitorKey, primary: L10n.tr("palette.ref.nextMonitor"), tap: L10n.tr("palette.ref.nextMonitor"))

        return HUDToolReference(
            id: .toolPalette,
            name: displayName,
            symbolName: resolvedIcon,
            accentHex: nil,
            subtitle: L10n.tr("palette.ref.subtitle"),
            keySummaries: slots
        )
    }
}

public enum ToolPaletteInput: Equatable, Sendable {
    case keyEdge(PhysicalKeyEdge)
    case repeatTimerFired(atNs: UInt64)
    case cancel
}

public enum ToolPaletteEffect: Equatable, Sendable {
    case performAction(Action)
    case switchMonitor(nextIndex: Int)
    case scheduleRepeat(fireAtNs: UInt64)
    case cancelRepeat
    case flashHint(String)
    case dismissed
}

public struct ToolPaletteSnapshot: Equatable, Sendable {
    public let pageIndex: Int
    public let pageID: String
    public let pageName: String
    public let pageNames: [String]
    public let columns: Int
    public let items: [ToolPaletteItem]
    public let selectedIndex: Int
    public let pressedItemIndex: Int?
    public let monitorIndex: Int
    public let monitorCount: Int
    public let isDone: Bool

    public init(
        pageIndex: Int,
        pageID: String,
        pageName: String,
        pageNames: [String],
        columns: Int,
        items: [ToolPaletteItem],
        selectedIndex: Int,
        pressedItemIndex: Int?,
        monitorIndex: Int,
        monitorCount: Int,
        isDone: Bool
    ) {
        self.pageIndex = pageIndex
        self.pageID = pageID
        self.pageName = pageName
        self.pageNames = pageNames
        self.columns = columns
        self.items = items
        self.selectedIndex = selectedIndex
        self.pressedItemIndex = pressedItemIndex
        self.monitorIndex = monitorIndex
        self.monitorCount = monitorCount
        self.isDone = isDone
    }
}

public struct ToolPaletteOutput: Equatable, Sendable {
    public let effects: [ToolPaletteEffect]
    public let snapshot: ToolPaletteSnapshot

    public init(effects: [ToolPaletteEffect], snapshot: ToolPaletteSnapshot) {
        self.effects = effects
        self.snapshot = snapshot
    }
}

/// Pure, virtual-clock driven state machine for the built-in D-Pad Tool Palette (`ToolID.toolPalette`).
public struct ToolPaletteEngine: Equatable, Sendable {
    public let config: ToolPaletteConfig
    public private(set) var pageIndex: Int
    public private(set) var selectedIndex: Int
    public private(set) var pressedItemIndex: Int?
    public private(set) var monitorIndex: Int
    public private(set) var monitorCount: Int
    public private(set) var isDone: Bool

    private var repeatingKey: KeyID?
    private var repeatingAction: Action?
    private var preferredCol: Int

    public init(
        config: ToolPaletteConfig = .rc003Default(),
        initialPageIndex: Int = 0,
        initialSelectedIndex: Int = 0,
        monitorIndex: Int = 0,
        monitorCount: Int = 1
    ) {
        self.config = config
        self.monitorIndex = max(0, monitorIndex)
        self.monitorCount = max(1, monitorCount)
        self.isDone = config.pages.isEmpty

        if config.pages.isEmpty {
            self.pageIndex = 0
            self.selectedIndex = 0
            self.preferredCol = 0
        } else {
            let safePage = max(0, min(initialPageIndex, config.pages.count - 1))
            let page = config.pages[safePage]
            self.pageIndex = safePage
            self.selectedIndex = page.items.isEmpty ? 0 : max(0, min(initialSelectedIndex, page.items.count - 1))
            self.preferredCol = self.selectedIndex % max(1, page.columns)
        }
    }

    public var currentPage: ToolPalettePageSpec? {
        guard pageIndex >= 0, pageIndex < config.pages.count else { return nil }
        return config.pages[pageIndex]
    }

    public var snapshot: ToolPaletteSnapshot {
        let page = currentPage
        let cols = max(1, page?.columns ?? 3)
        let items = page?.items ?? []
        let safeSel = items.isEmpty ? 0 : max(0, min(selectedIndex, items.count - 1))
        return ToolPaletteSnapshot(
            pageIndex: pageIndex,
            pageID: page?.id ?? "",
            pageName: page?.displayName ?? "",
            pageNames: config.pages.map(\.displayName),
            columns: cols,
            items: items,
            selectedIndex: safeSel,
            pressedItemIndex: pressedItemIndex,
            monitorIndex: monitorIndex,
            monitorCount: monitorCount,
            isDone: isDone
        )
    }

    public mutating func setMonitorIndex(_ index: Int, count: Int) {
        monitorCount = max(1, count)
        monitorIndex = max(0, min(index, monitorCount - 1))
    }

    public mutating func handle(_ input: ToolPaletteInput) -> ToolPaletteOutput {
        var effects: [ToolPaletteEffect] = []

        switch input {
        case .cancel:
            if !isDone {
                clearRepeat(effects: &effects)
                pressedItemIndex = nil
                isDone = true
                effects.append(.dismissed)
            }

        case .repeatTimerFired(let nowNs):
            guard !isDone, let action = repeatingAction else { break }
            effects.append(.performAction(action))
            effects.append(.scheduleRepeat(fireAtNs: nowNs &+ UInt64(config.repeatIntervalMs) &* 1_000_000))

        case .keyEdge(let edge):
            guard !isDone else { break }
            switch edge.kind {
            case .down:
                handleKeyDown(edge.key, atNs: edge.timestampNs, effects: &effects)
            case .up:
                handleKeyUp(edge.key, effects: &effects)
            }
        }

        return ToolPaletteOutput(effects: effects, snapshot: snapshot)
    }

    // MARK: - Key Edge Handling

    private mutating func handleKeyDown(_ key: KeyID, atNs nowNs: UInt64, effects: inout [ToolPaletteEffect]) {
        if key == config.closeKey || (config.altCloseKey != nil && key == config.altCloseKey) {
            clearRepeat(effects: &effects)
            pressedItemIndex = nil
            isDone = true
            effects.append(.dismissed)
            return
        }

        if key == config.prevPageKey {
            clearRepeat(effects: &effects)
            pressedItemIndex = nil
            switchPage(step: -1)
            return
        }

        if key == config.nextPageKey {
            clearRepeat(effects: &effects)
            pressedItemIndex = nil
            switchPage(step: 1)
            return
        }

        if key == config.nextMonitorKey {
            clearRepeat(effects: &effects)
            pressedItemIndex = nil
            if monitorCount > 1 {
                let nextIdx = (monitorIndex + 1) % monitorCount
                effects.append(.switchMonitor(nextIndex: nextIdx))
            } else {
                effects.append(.flashHint(L10n.tr("vk.hint.singleMonitor")))
            }
            return
        }

        switch key {
        case .up:
            clearRepeat(effects: &effects)
            pressedItemIndex = nil
            moveVertical(delta: -1)
            return
        case .down:
            clearRepeat(effects: &effects)
            pressedItemIndex = nil
            moveVertical(delta: 1)
            return
        case .left:
            clearRepeat(effects: &effects)
            pressedItemIndex = nil
            moveHorizontal(delta: -1)
            return
        case .right:
            clearRepeat(effects: &effects)
            pressedItemIndex = nil
            moveHorizontal(delta: 1)
            return
        default:
            break
        }

        if key == config.confirmKey {
            triggerSelectedItem(key: key, forceKeepOpen: false, atNs: nowNs, effects: &effects)
            return
        }

        if let keepKey = config.keepOpenTriggerKey, key == keepKey {
            triggerSelectedItem(key: key, forceKeepOpen: true, atNs: nowNs, effects: &effects)
            return
        }
    }

    private mutating func handleKeyUp(_ key: KeyID, effects: inout [ToolPaletteEffect]) {
        if repeatingKey == key {
            clearRepeat(effects: &effects)
        }
        if key == config.confirmKey || key == config.keepOpenTriggerKey {
            pressedItemIndex = nil
        }
    }

    private mutating func triggerSelectedItem(
        key: KeyID,
        forceKeepOpen: Bool,
        atNs nowNs: UInt64,
        effects: inout [ToolPaletteEffect]
    ) {
        guard let page = currentPage,
              selectedIndex >= 0,
              selectedIndex < page.items.count else { return }

        let item = page.items[selectedIndex]
        clearRepeat(effects: &effects)

        let shouldDismiss = !forceKeepOpen && item.dismissAfterTrigger
        if shouldDismiss {
            pressedItemIndex = nil
            isDone = true
            effects.append(.dismissed)
            effects.append(.performAction(item.action))
        } else {
            pressedItemIndex = selectedIndex
            effects.append(.performAction(item.action))
            // Allow holding confirm/keep-open key to smoothly repeat non-dismissing actions (e.g. Vol± / Space / Bright±).
            if canRepeatAction(item.action) {
                repeatingKey = key
                repeatingAction = item.action
                effects.append(.scheduleRepeat(fireAtNs: nowNs &+ UInt64(config.repeatDelayMs) &* 1_000_000))
            }
        }
    }

    private func canRepeatAction(_ action: Action) -> Bool {
        switch action {
        case .input:
            return true
        case .os(.cycleVoiceMicSource), .os(.switchInputSource):
            return true
        default:
            return false
        }
    }

    private mutating func clearRepeat(effects: inout [ToolPaletteEffect]) {
        if repeatingKey != nil || repeatingAction != nil {
            repeatingKey = nil
            repeatingAction = nil
            effects.append(.cancelRepeat)
        }
    }

    // MARK: - Grid & Page Navigation

    private mutating func switchPage(step: Int) {
        guard config.pages.count > 1 else { return }
        let count = config.pages.count
        pageIndex = ((pageIndex + step) % count + count) % count
        guard let page = currentPage, !page.items.isEmpty else {
            selectedIndex = 0
            preferredCol = 0
            return
        }
        selectedIndex = min(selectedIndex, page.items.count - 1)
        preferredCol = selectedIndex % max(1, page.columns)
    }

    private mutating func moveHorizontal(delta: Int) {
        guard let page = currentPage, !page.items.isEmpty else { return }
        let cols = max(1, page.columns)
        let row = selectedIndex / cols
        let rowStart = row * cols
        let rowEnd = min(page.items.count, rowStart + cols)
        let rowCount = max(1, rowEnd - rowStart)
        let localCol = selectedIndex - rowStart
        let nextCol = ((localCol + delta) % rowCount + rowCount) % rowCount
        selectedIndex = rowStart + nextCol
        preferredCol = nextCol
    }

    private mutating func moveVertical(delta: Int) {
        guard let page = currentPage, !page.items.isEmpty else { return }
        let cols = max(1, page.columns)
        let totalRows = max(1, (page.items.count + cols - 1) / cols)
        guard totalRows > 1 else { return }

        let currentRow = selectedIndex / cols
        let nextRow = ((currentRow + delta) % totalRows + totalRows) % totalRows
        let rowStart = nextRow * cols
        let rowEnd = min(page.items.count, rowStart + cols)
        let targetCol = min(preferredCol, max(0, rowEnd - rowStart - 1))
        selectedIndex = rowStart + targetCol
    }
}
