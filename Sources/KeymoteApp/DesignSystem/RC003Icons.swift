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
/// - `keymote-mark.svg`: pure monochrome solid template mark with D-pad & keys (menu bar connected / active)
/// - `keymote-mark-idle.svg`: identical solid outer silhouette without inner cutouts (menu bar disconnected / asleep)
/// - `keymote-mark-outline.svg`: wireframe outline variant matched to SF Symbols stroke weight (Settings sidebar / UI)
/// - `keymote-app-icon.svg`: full CrAnE brushed-aluminum app & documentation icon (source for `AppIcon.icns`)
enum KeymoteBrandIcons {
    static let markResourceName = "keymote-mark"
    static let idleMarkResourceName = "keymote-mark-idle"
    static let outlineMarkResourceName = "keymote-mark-outline"
    static let appIconResourceName = "keymote-app-icon"

    enum MarkVariant: Hashable {
        case solidConnected
        case solidIdle
        case outline

        var resourceName: String {
            switch self {
            case .solidConnected: return KeymoteBrandIcons.markResourceName
            case .solidIdle: return KeymoteBrandIcons.idleMarkResourceName
            case .outline: return KeymoteBrandIcons.outlineMarkResourceName
            }
        }
    }

    private struct MarkCacheKey: Hashable {
        let variant: MarkVariant
        let sizeTenths: Int
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var markDataCache: [MarkVariant: Data] = [:]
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
            // Pin explicitly to the highest-resolution 1024x1024 representation so SwiftUI's
            // `.resizable().interpolation(.high)` always downsamples cleanly at Retina DPI
            // instead of selecting a lower-resolution .icns bitmap.
            if let hiResRep = icnsImg.representations.max(by: { $0.pixelsWide < $1.pixelsWide }),
               let cgImage = hiResRep.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                resolved = NSImage(
                    cgImage: cgImage,
                    size: NSSize(width: CGFloat(hiResRep.pixelsWide) / 2.0, height: CGFloat(hiResRep.pixelsHigh) / 2.0)
                )
            } else {
                resolved = icnsImg
            }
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

    /// Vector-sized monochrome template `NSImage` for the macOS menu bar and UI navigation.
    /// - Parameters:
    ///   - size: Square point size.
    ///   - connected: When `outline` is false, selects solid connected vs idle silhouette.
    ///   - outline: When `true`, renders the wireframe `keymote-mark-outline.svg` matched to SF Symbols stroke weight.
    static func templateMark(size: CGFloat, connected: Bool = true, outline: Bool = false) -> NSImage? {
        let variant: MarkVariant = outline ? .outline : (connected ? .solidConnected : .solidIdle)
        let clamped = max(10, size)
        let cacheKey = MarkCacheKey(variant: variant, sizeTenths: Int((clamped * 10).rounded()))

        lock.lock()
        if let cached = markImageCache[cacheKey] {
            lock.unlock()
            return cached
        }
        let cachedData = markDataCache[variant]
        lock.unlock()

        let data: Data
        if let cachedData {
            data = cachedData
        } else if let loaded = RC003IconLibrary.loadNamedSVGData(name: variant.resourceName) {
            lock.lock()
            markDataCache[variant] = loaded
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
        if templateMark(size: 16, outline: true) == nil {
            missing.append("\(outlineMarkResourceName).svg")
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
    var outline: Bool = false

    var body: some View {
        if let image = KeymoteBrandIcons.templateMark(size: size, connected: connected, outline: outline) {
            Image(nsImage: image)
                .renderingMode(.template)
                .frame(width: size, height: size)
        } else {
            Image(systemName: (connected && !outline) ? "av.remote.fill" : "av.remote")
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
/// Uses dark overlay colors by default, or adaptive Settings paper colors when `palette` is supplied.
struct RC003LegendSegment: View {
    let keyGroups: [[KeyID]]
    let label: String
    var iconSize: CGFloat = 12
    var font: Font = KM.TypeScale.caption(.regular)
    var palette: KM.PopoverPalette? = nil

    init(
        _ keys: [KeyID],
        label: String,
        iconSize: CGFloat = 12,
        font: Font = KM.TypeScale.caption(.regular),
        palette: KM.PopoverPalette? = nil
    ) {
        self.keyGroups = [keys]
        self.label = label
        self.iconSize = iconSize
        self.font = font
        self.palette = palette
    }

    init(
        alternatives keyGroups: [[KeyID]],
        label: String,
        iconSize: CGFloat = 12,
        font: Font = KM.TypeScale.caption(.regular),
        palette: KM.PopoverPalette? = nil
    ) {
        self.keyGroups = keyGroups
        self.label = label
        self.iconSize = iconSize
        self.font = font
        self.palette = palette
    }

    var body: some View {
        let iconColor = palette?.inkPrimary ?? KM.Overlay.inkPrimary
        let labelColor = palette?.inkSecondary ?? KM.Overlay.inkSecondary
        let mutedColor = palette?.inkMuted ?? KM.Overlay.inkMuted

        HStack(spacing: KM.Space.xxs) {
            HStack(spacing: KM.Space.xxxs) {
                ForEach(Array(keyGroups.enumerated()), id: \.offset) { groupIdx, group in
                    if groupIdx > 0 {
                        Text("/")
                            .font(KM.TypeScale.micro(.regular, mono: true))
                            .foregroundStyle(mutedColor)
                            .padding(.horizontal, 1)
                    }
                    HStack(spacing: 1) {
                        ForEach(group, id: \.self) { key in
                            RC003KeyIcon(key: key, size: iconSize)
                                .foregroundStyle(iconColor)
                        }
                    }
                }
            }
            Text(label)
                .font(font)
                .foregroundStyle(labelColor)
        }
        .fixedSize()
    }
}

/// Quiet bullet separator between `RC003LegendSegment` items.
struct RC003LegendDot: View {
    var palette: KM.PopoverPalette? = nil

    var body: some View {
        Text("·")
            .font(KM.TypeScale.caption(.regular))
            .foregroundStyle(palette?.inkMuted ?? KM.Overlay.inkMuted)
    }
}

// MARK: - Unified Solid-Triangle Directional Glyph Renderer (Matches `rc003-{up,down,left,right}.svg`)

/// Single-source renderer for RC003 D-pad solid equilateral triangles shared between
/// `GridPointerOverlayView` and Settings' interactive `GridPointerToolEditorView`.
enum RC003DirectionGlyphs {
    /// Parses a Grid Pointer cell label (e.g. `"↑"`, `"←↑↓"`, `"▲▶"`) into directional `KeyID`s.
    /// Returns `nil` if the label is empty or contains non-directional characters.
    static func directionKeys(from label: String) -> [KeyID]? {
        guard !label.isEmpty else { return nil }
        var result: [KeyID] = []
        result.reserveCapacity(label.count)
        for ch in label {
            switch ch {
            case "↑", "▲": result.append(.up)
            case "→", "▶": result.append(.right)
            case "←", "◀": result.append(.left)
            case "↓", "▼": result.append(.down)
            default: return nil
            }
        }
        return result
    }

    /// Renders a sequence of crisp solid equilateral triangles matching `rc003-{up,down,left,right}.svg`
    /// with progressive luminance emphasis (immediate next tap brightest, subsequent lookahead steps softer).
    static func drawTriangleSequence(
        in context: inout GraphicsContext,
        keys: [KeyID],
        center: CGPoint,
        glyphSize: CGFloat,
        color: Color = KM.Overlay.inkPrimary,
        halo: Color = KM.Overlay.glyphHalo
    ) {
        let count = keys.count
        guard count > 0 else { return }
        let triBase = glyphSize * 0.72
        let spacing = triBase * 0.42
        let totalWidth = CGFloat(count) * triBase + CGFloat(max(0, count - 1)) * spacing
        let startX = center.x - totalWidth / 2 + triBase / 2
        let opacities: [Double] = [0.96, 0.74, 0.56]

        var shadowedCtx = context
        shadowedCtx.addFilter(.shadow(color: halo, radius: max(1.5, glyphSize * 0.08), x: 0, y: 1))

        for (idx, key) in keys.enumerated() {
            let cx = startX + CGFloat(idx) * (triBase + spacing)
            let path = trianglePath(for: key, center: CGPoint(x: cx, y: center.y), base: triBase)
            let alpha = idx < opacities.count ? opacities[idx] : 0.56
            shadowedCtx.fill(path, with: .color(color.opacity(alpha)))
        }
    }

    /// Equilateral solid triangle matching `rc003-{up,down,left,right}.svg` (`altitude = base * √3 / 2`).
    static func trianglePath(for key: KeyID, center: CGPoint, base: CGFloat) -> Path {
        let hb = base / 2.0
        let hh = base * 0.4330127019 // (sqrt(3) / 2) / 2
        var p = Path()

        switch key {
        case .up:
            p.move(to: CGPoint(x: center.x, y: center.y - hh))
            p.addLine(to: CGPoint(x: center.x + hb, y: center.y + hh))
            p.addLine(to: CGPoint(x: center.x - hb, y: center.y + hh))

        case .down:
            p.move(to: CGPoint(x: center.x, y: center.y + hh))
            p.addLine(to: CGPoint(x: center.x - hb, y: center.y - hh))
            p.addLine(to: CGPoint(x: center.x + hb, y: center.y - hh))

        case .left:
            p.move(to: CGPoint(x: center.x - hh, y: center.y))
            p.addLine(to: CGPoint(x: center.x + hh, y: center.y - hb))
            p.addLine(to: CGPoint(x: center.x + hh, y: center.y + hb))

        case .right:
            p.move(to: CGPoint(x: center.x + hh, y: center.y))
            p.addLine(to: CGPoint(x: center.x - hh, y: center.y + hb))
            p.addLine(to: CGPoint(x: center.x - hh, y: center.y - hb))

        default:
            p.addEllipse(in: CGRect(x: center.x - hb * 0.5, y: center.y - hb * 0.5, width: hb, height: hb))
            return p
        }

        p.closeSubpath()
        return p
    }
}
