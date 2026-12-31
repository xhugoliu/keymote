import Foundation

/// Curated monochrome SF Symbol categories exposed across Layer, Tool, and Tool Palette icon pickers.
public enum KeymoteIconCategory: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case workspace
    case tools
    case media
    case apps
    case system
    case actions

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .workspace: return L10n.tr("iconCat.workspace")
        case .tools: return L10n.tr("iconCat.tools")
        case .media: return L10n.tr("iconCat.media")
        case .apps: return L10n.tr("iconCat.apps")
        case .system: return L10n.tr("iconCat.system")
        case .actions: return L10n.tr("iconCat.actions")
        }
    }

    public var symbols: [String] {
        switch self {
        case .workspace:
            return [
                "macwindow",
                "rectangle.on.rectangle",
                "macwindow.on.rectangle",
                "rectangle.stack",
                "square.stack.3d.up",
                "rectangle.3.group",
                "menubar.dock.rectangle",
                "sidebar.left",
                "square.split.2x1",
                "rectangle.split.2x2",
                "star",
                "bookmark",
            ]
        case .tools:
            return [
                "viewfinder",
                "scope",
                "cursorarrow",
                "keyboard",
                "square.grid.2x2",
                "square.grid.3x3",
                "wrench.and.screwdriver",
                "hammer",
                "slider.horizontal.3",
                "command",
                "gearshape",
                "sparkles",
            ]
        case .media:
            return [
                "play.rectangle",
                "playpause",
                "music.note",
                "film",
                "tv",
                "headphones",
                "speaker.wave.1",
                "speaker.wave.2",
                "speaker.wave.3",
                "speaker.slash",
                "mic",
                "waveform",
            ]
        case .apps:
            return [
                "safari",
                "globe",
                "terminal",
                "chevron.left.forwardslash.chevron.right",
                "folder",
                "doc.text",
                "note.text",
                "pencil",
                "paintbrush",
                "photo",
                "gamecontroller",
                "book",
            ]
        case .system:
            return [
                "magnifyingglass",
                "camera.viewfinder",
                "sun.max",
                "sun.min",
                "moon",
                "lock",
                "eye.slash",
                "display",
                "desktopcomputer",
                "bell",
                "power",
                "xmark.octagon",
            ]
        case .actions:
            return [
                "arrow.left.square",
                "arrow.right.square",
                "arrow.up.left.and.arrow.down.right",
                "arrow.clockwise",
                "arrow.uturn.backward",
                "bolt",
                "bolt.horizontal",
                "plus.square",
                "doc.on.doc",
                "paperplane",
                "pin",
                "flag",
            ]
        }
    }
}

/// Centralized single source of truth for Keymote's icon taxonomy across Core, Runtime, and App UI.
///
/// Keymote organizes icons into four strict tiers:
/// 1. **Brand & Hardware SVGs** (`Sources/KeymoteApp/Resources/Icons/`):
///    - Brand marks: `keymote-app-icon.svg`, `keymote-mark.svg`, `keymote-mark-idle.svg`
///    - RC003 13 physical keys: `rc003-*.svg` (rendered via `RC003KeyIcon`)
/// 2. **Navigation & Chrome SF Symbols** (`KeymoteIconCatalog.Chrome`):
///    - Settings sidebar tabs, status indicators, and standard UI controls (zero collision with tool icons).
/// 3. **Built-in Default Layer & Tool Identity Icons**:
///    - Layers: `window` (`macwindow`), `tab` (`rectangle.on.rectangle`), `media` (`play.rectangle`), custom fallback (`square.stack.3d.up`).
///    - Tools: `gridPointer` (`viewfinder`), `virtualKeyboard` (`keyboard`), `toolPalette` (`square.grid.2x2`), `appSwitcher` (`rectangle.stack`).
/// 4. **Curated Categorized Picker Symbols** (`KeymoteIconCategory`):
///    - 6 categories × 12 monochrome macOS 14+ SF Symbols (72 symbols) shared by Layers, Tools, and Tool Palette cards.
public enum KeymoteIconCatalog {
    /// Centralized chrome SF Symbols for Settings navigation & system UI.
    public enum Chrome {
        public static let tools = "wrench.and.screwdriver"
        public static let appRules = "app.badge"
        public static let inputAndTiming = "slider.horizontal.3"
        public static let generalAndAppearance = "gearshape"
        public static let configAndSecurity = "doc.badge.gearshape"
        public static let charging = "bolt.fill"
        public static let layerStackFallback = "square.stack.3d.up"
        public static let toolFallback = "wrench.and.screwdriver"
    }

    /// Default SF Symbol for a layer when `layer.icon` is nil or empty.
    public static func defaultLayerIcon(for id: LayerID) -> String {
        switch id {
        case .window: return "macwindow"
        case .tab: return "rectangle.on.rectangle"
        case .media: return "play.rectangle"
        default: return Chrome.layerStackFallback
        }
    }

    /// Default SF Symbol for a built-in interactive tool when `config.icon` is nil or empty.
    public static func defaultToolIcon(for id: ToolID) -> String {
        switch id {
        case .gridPointer: return "viewfinder"
        case .virtualKeyboard: return "keyboard"
        case .toolPalette: return "square.grid.2x2"
        case .appSwitcher: return "rectangle.stack"
        default: return Chrome.toolFallback
        }
    }

    /// Flattened deduplicated list of all curated picker SF Symbols in category order.
    public static var allCuratedSymbols: [String] {
        KeymoteIconCategory.allCases.flatMap(\.symbols)
    }

    /// Finds the category containing `symbol`, if it belongs to the curated catalog.
    public static func category(containing symbol: String) -> KeymoteIconCategory? {
        KeymoteIconCategory.allCases.first { $0.symbols.contains(symbol) }
    }

    /// Normalizes a user-supplied custom icon override string against an optional built-in default icon:
    /// trims whitespace, collapses empty strings or exact default matches back to `nil` (zero-diff default).
    public static func normalizedCustomIcon(_ raw: String?, defaultIcon: String? = nil) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if let defaultIcon, trimmed == defaultIcon {
            return nil
        }
        return trimmed
    }

    /// Normalizes a user-supplied custom tool name against its localized built-in default:
    /// trims whitespace, collapses empty strings or exact default matches back to `nil` (preserves live i18n).
    public static func normalizedCustomToolName(_ raw: String?, for toolID: ToolID) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed == toolID.displayName {
            return nil
        }
        return trimmed
    }
}
