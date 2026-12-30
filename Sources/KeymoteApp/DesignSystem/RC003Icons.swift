import AppKit
import KeymoteCore
import SwiftUI

/// Single-source SVG icon loader for all 13 physical RC003 keys.
///
/// Loads canonical `24×24` `.svg` assets from `Resources/Icons/rc003-*.svg`
/// (copied into `Keymote.app/Contents/Resources/Icons/` for packaged builds, or via SwiftPM's `Bundle.module`),
/// rendering each via native AppKit `_NSSVGImageRep` sized to exact requested point dimensions for razor-sharp
/// Retina vector crispness and template tinting across the remote body, key cards, badges, and legends.
enum RC003IconLibrary {
    private struct CacheKey: Hashable {
        let key: KeyID
        let sizeTenths: Int
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var svgDataCache: [KeyID: Data] = [:]
    private nonisolated(unsafe) static var imageCache: [CacheKey: NSImage] = [:]

    static let allKeys: [KeyID] = [
        .power, .voice,
        .up, .down, .left, .right, .ok,
        .back, .home, .menu,
        .volUp, .volDown, .tv,
    ]

    static func resourceName(for key: KeyID) -> String? {
        switch key {
        case .power:   return "rc003-power"
        case .voice:   return "rc003-voice"
        case .up:      return "rc003-up"
        case .down:    return "rc003-down"
        case .left:    return "rc003-left"
        case .right:   return "rc003-right"
        case .ok:      return "rc003-ok"
        case .back:    return "rc003-back"
        case .home:    return "rc003-home"
        case .menu:    return "rc003-menu"
        case .volUp:   return "rc003-vol-up"
        case .volDown: return "rc003-vol-down"
        case .tv:      return "rc003-tv"
        default:       return nil
        }
    }

    /// Returns a vector-sized template `NSImage` for the given RC003 key, cached by `(key, size)`.
    static func templateImage(for key: KeyID, size: CGFloat) -> NSImage? {
        let clamped = max(6, size)
        let cacheKey = CacheKey(key: key, sizeTenths: Int((clamped * 10).rounded()))

        lock.lock()
        if let cached = imageCache[cacheKey] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let data = loadSVGData(for: key),
              let image = NSImage(data: data) else {
            return nil
        }
        image.size = NSSize(width: clamped, height: clamped)
        image.isTemplate = true

        lock.lock()
        imageCache[cacheKey] = image
        lock.unlock()
        return image
    }

    /// Returns any keys whose canonical SVG asset failed to load (used by `--self-test`).
    static func missingIcons() -> [KeyID] {
        allKeys.filter { templateImage(for: $0, size: 16) == nil }
    }

    private static func loadSVGData(for key: KeyID) -> Data? {
        lock.lock()
        if let cached = svgDataCache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let name = resourceName(for: key),
              let url = resolveURL(name: name),
              let data = try? Data(contentsOf: url) else {
            return nil
        }

        lock.lock()
        svgDataCache[key] = data
        lock.unlock()
        return data
    }

    private static func resolveURL(name: String) -> URL? {
        // 1. Packaged `.app` bundle (`Keymote.app/Contents/Resources/Icons/rc003-*.svg`)
        if let appIconURL = Bundle.main.resourceURL?
            .appendingPathComponent("Icons", isDirectory: true)
            .appendingPathComponent("\(name).svg"),
           FileManager.default.fileExists(atPath: appIconURL.path) {
            return appIconURL
        }

        // 2. SwiftPM resource bundle (`swift run` / `swift test`)
        #if SWIFT_PACKAGE
        if let modURL = Bundle.module.url(forResource: name, withExtension: "svg", subdirectory: "Icons") {
            return modURL
        }
        if let modFlatURL = Bundle.module.url(forResource: name, withExtension: "svg") {
            return modFlatURL
        }
        #endif

        // 3. Development fallback relative to current working directory (e.g. offscreen QA scripts)
        let devURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/KeymoteApp/Resources/Icons/\(name).svg")
        if FileManager.default.fileExists(atPath: devURL.path) {
            return devURL
        }

        return nil
    }

    /// Loads any named canonical `.svg` asset from `Resources/Icons/<name>.svg`.
    fileprivate static func loadNamedSVGData(name: String) -> Data? {
        guard let url = resolveURL(name: name) else { return nil }
        return try? Data(contentsOf: url)
    }

    /// Returns whether a named `.svg` asset exists in the active bundle/resource search path.
    fileprivate static func namedSVGExists(name: String) -> Bool {
        resolveURL(name: name) != nil
    }
}

// MARK: - Keymote Brand Mark & App Icon Assets

/// Loader for Keymote's own vector brand icons:
/// - `keymote-mark.svg`: pure monochrome single-path template mark with D-pad & keys (connected / active)
/// - `keymote-mark-idle.svg`: identical outer silhouette without inner D-pad/key cutouts (disconnected / asleep)
/// - `keymote-app-icon.svg`: full CrAnE brushed-aluminum app & documentation icon (source for `AppIcon.icns`)
enum KeymoteBrandIcons {
    static let markResourceName = "keymote-mark"
    static let idleMarkResourceName = "keymote-mark-idle"
    static let appIconResourceName = "keymote-app-icon"

    private struct MarkCacheKey: Hashable {
        let connected: Bool
        let sizeTenths: Int
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var markDataCache: [Bool: Data] = [:]
    private nonisolated(unsafe) static var markImageCache: [MarkCacheKey: NSImage] = [:]
    private nonisolated(unsafe) static var cachedAppIcon: NSImage?

    /// Full CrAnE brushed-aluminum App Icon (`AppIcon.icns` in packaged `.app`, falling back to `keymote-app-icon.svg`).
    static func appIconImage() -> NSImage? {
        lock.lock()
        if let cachedAppIcon {
            lock.unlock()
            return cachedAppIcon
        }
        lock.unlock()

        let resolved: NSImage?
        if let icnsURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icnsImg = NSImage(contentsOf: icnsURL) {
            resolved = icnsImg
        } else if let svgData = RC003IconLibrary.loadNamedSVGData(name: appIconResourceName),
                  let svgImg = NSImage(data: svgData) {
            resolved = svgImg
        } else {
            resolved = nil
        }

        if let resolved {
            lock.lock()
            cachedAppIcon = resolved
            lock.unlock()
        }
        return resolved
    }

    /// Vector-sized monochrome template `NSImage` for the macOS menu bar and small UI badges.
    /// - Parameter connected: When `true`, renders D-pad & key cutouts; when `false`, renders the solid asleep silhouette.
    static func templateMark(size: CGFloat, connected: Bool = true) -> NSImage? {
        let clamped = max(10, size)
        let cacheKey = MarkCacheKey(connected: connected, sizeTenths: Int((clamped * 10).rounded()))

        lock.lock()
        if let cached = markImageCache[cacheKey] {
            lock.unlock()
            return cached
        }
        let cachedData = markDataCache[connected]
        lock.unlock()

        let resourceName = connected ? markResourceName : idleMarkResourceName
        let data: Data
        if let cachedData {
            data = cachedData
        } else if let loaded = RC003IconLibrary.loadNamedSVGData(name: resourceName) {
            lock.lock()
            markDataCache[connected] = loaded
            lock.unlock()
            data = loaded
        } else {
            return nil
        }

        guard let image = NSImage(data: data) else { return nil }
        image.size = NSSize(width: clamped, height: clamped)
        image.isTemplate = true
        image.accessibilityDescription = "Keymote"

        lock.lock()
        markImageCache[cacheKey] = image
        lock.unlock()
        return image
    }

    /// Verifies all canonical Keymote brand SVG assets are packaged and loadable (`--self-test`).
    static func missingBrandAssets() -> [String] {
        var missing: [String] = []
        if templateMark(size: 18, connected: true) == nil {
            missing.append("\(markResourceName).svg")
        }
        if templateMark(size: 18, connected: false) == nil {
            missing.append("\(idleMarkResourceName).svg")
        }
        if !RC003IconLibrary.namedSVGExists(name: appIconResourceName) {
            missing.append("\(appIconResourceName).svg")
        }
        return missing
    }
}

/// Renders Keymote's full CrAnE App Icon (`AppIcon.icns` / `keymote-app-icon.svg`).
struct KeymoteAppIconView: View {
    var size: CGFloat = 56

    var body: some View {
        if let image = KeymoteBrandIcons.appIconImage() {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            KeymoteMarkIcon(size: size * 0.5, connected: true)
                .frame(width: size, height: size)
        }
    }
}

/// Renders Keymote's pure monochrome template mark tinted by `.foregroundStyle(...)`.
struct KeymoteMarkIcon: View {
    var size: CGFloat = 15
    var connected: Bool = true

    var body: some View {
        if let image = KeymoteBrandIcons.templateMark(size: size, connected: connected) {
            Image(nsImage: image)
                .renderingMode(.template)
                .frame(width: size, height: size)
        } else {
            Image(systemName: connected ? "av.remote.fill" : "av.remote")
                .font(.system(size: size, weight: .medium))
                .frame(width: size, height: size)
        }
    }
}

// MARK: - SwiftUI Icon & Legend Primitives

/// Renders one of the 13 canonical RC003 SVG icons tinted by the current `.foregroundStyle(...)`.
struct RC003KeyIcon: View {
    let key: KeyID
    var size: CGFloat = 14

    var body: some View {
        if let image = RC003IconLibrary.templateImage(for: key, size: size) {
            Image(nsImage: image)
                .renderingMode(.template)
                .frame(width: size, height: size)
        } else {
            Image(systemName: RC003HardwareSpec.descriptorByKey[key]?.symbolName ?? "circle")
                .font(.system(size: size * 0.78, weight: .medium))
                .frame(width: size, height: size)
        }
    }
}

/// Compact inline legend item pairing physical RC003 SVG icon(s) with a short action verb.
struct RC003LegendSegment: View {
    let keyGroups: [[KeyID]]
    let label: String
    var iconSize: CGFloat = 12
    var font: Font = KM.TypeScale.caption(.regular)

    init(_ keys: [KeyID], label: String, iconSize: CGFloat = 12, font: Font = KM.TypeScale.caption(.regular)) {
        self.keyGroups = [keys]
        self.label = label
        self.iconSize = iconSize
        self.font = font
    }

    init(alternatives keyGroups: [[KeyID]], label: String, iconSize: CGFloat = 12, font: Font = KM.TypeScale.caption(.regular)) {
        self.keyGroups = keyGroups
        self.label = label
        self.iconSize = iconSize
        self.font = font
    }

    var body: some View {
        HStack(spacing: KM.Space.xxs) {
            HStack(spacing: KM.Space.xxxs) {
                ForEach(Array(keyGroups.enumerated()), id: \.offset) { groupIdx, group in
                    if groupIdx > 0 {
                        Text("/")
                            .font(KM.TypeScale.micro(.regular, mono: true))
                            .foregroundStyle(KM.Overlay.inkMuted)
                            .padding(.horizontal, 1)
                    }
                    HStack(spacing: 1) {
                        ForEach(group, id: \.self) { key in
                            RC003KeyIcon(key: key, size: iconSize)
                                .foregroundStyle(KM.Overlay.inkPrimary)
                        }
                    }
                }
            }
            Text(label)
                .font(font)
                .foregroundStyle(KM.Overlay.inkSecondary)
        }
        .fixedSize()
    }
}

/// Quiet bullet separator between `RC003LegendSegment` items.
struct RC003LegendDot: View {
    var body: some View {
        Text("·")
            .font(KM.TypeScale.caption(.regular))
            .foregroundStyle(KM.Overlay.inkMuted)
    }
}
