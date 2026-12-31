import AppKit
import CoreGraphics
import Foundation
import KeymoteCore
import KeymoteMac
import SwiftUI

/// Headless programmatic showcase renderer (`Keymote --render-showcase`) that drives real
/// `KeymoteCore` engines and renders real `KeymoteApp` SwiftUI views offscreen into crisp
/// bilingual WebP assets (3 static + 3 animated = 12 files in `docs/assets/`).
@MainActor
enum KeymoteShowcaseCLI {
    enum AssetKind: String, CaseIterable {
        case overview
        case gridPointer = "grid-pointer"
        case virtualKeyboard = "virtual-keyboard"
        case toolPalette = "tool-palette"
        case settings
        case menubarVoice = "menubar-voice"
    }

    struct Options {
        var outputDir: URL
        var languages: [ResolvedLanguage] = [.zhHans, .en]
        var assets: [AssetKind] = AssetKind.allCases
        var sampleDir: URL?
        var staticQuality: Int = 90
        var animQuality: Int = 82
    }

    static func run(arguments: [String]) -> Int32 {
        do {
            let options = parseOptions(arguments)
            let cwebp = try findBinary(name: "cwebp", envKey: "CWEBP_BIN")
            let img2webp = try findBinary(name: "img2webp", envKey: "IMG2WEBP_BIN")

            try FileManager.default.createDirectory(at: options.outputDir, withIntermediateDirectories: true)
            if let sampleDir = options.sampleDir {
                try FileManager.default.createDirectory(at: sampleDir, withIntermediateDirectories: true)
            }

            let encoder = WebPEncoder(cwebpBin: cwebp, img2webpBin: img2webp)

            for lang in options.languages {
                L10n.setPreference(lang == .zhHans ? .zhHans : .en)
                let suffix = (lang == .en) ? "-en" : ""

                for asset in options.assets {
                    let filename = "\(asset.rawValue)\(suffix).webp"
                    let outURL = options.outputDir.appendingPathComponent(filename)
                    let t0 = CFAbsoluteTimeGetCurrent()

                    switch asset {
                    case .overview:
                        let cg = try renderOverview(language: lang)
                        try encoder.encodeStatic(cgImage: cg, to: outURL, quality: options.staticQuality)
                        try dumpStaticSampleIfNeeded(cg, name: "\(asset.rawValue)\(suffix)", sampleDir: options.sampleDir)
                        logAsset(outURL, frames: 1, durationSec: nil, elapsed: CFAbsoluteTimeGetCurrent() - t0)

                    case .settings:
                        let cg = try renderSettings(language: lang)
                        try encoder.encodeStatic(cgImage: cg, to: outURL, quality: options.staticQuality)
                        try dumpStaticSampleIfNeeded(cg, name: "\(asset.rawValue)\(suffix)", sampleDir: options.sampleDir)
                        logAsset(outURL, frames: 1, durationSec: nil, elapsed: CFAbsoluteTimeGetCurrent() - t0)

                    case .menubarVoice:
                        let cg = try renderMenuBarVoice(language: lang)
                        try encoder.encodeStatic(cgImage: cg, to: outURL, quality: options.staticQuality)
                        try dumpStaticSampleIfNeeded(cg, name: "\(asset.rawValue)\(suffix)", sampleDir: options.sampleDir)
                        logAsset(outURL, frames: 1, durationSec: nil, elapsed: CFAbsoluteTimeGetCurrent() - t0)

                    case .gridPointer:
                        let frames = try ShowcaseAnimatedScenes.renderGridPointerFrames(language: lang)
                        try encoder.encodeAnimated(frames: frames, to: outURL, quality: options.animQuality)
                        try dumpAnimatedSamplesIfNeeded(frames, prefix: "\(asset.rawValue)\(suffix)", sampleDir: options.sampleDir)
                        let loopSec = Double(frames.reduce(0) { $0 + $1.durationMs }) / 1000.0
                        logAsset(outURL, frames: frames.count, durationSec: loopSec, elapsed: CFAbsoluteTimeGetCurrent() - t0)

                    case .virtualKeyboard:
                        let frames = try ShowcaseAnimatedScenes.renderVirtualKeyboardFrames(language: lang)
                        try encoder.encodeAnimated(frames: frames, to: outURL, quality: options.animQuality)
                        try dumpAnimatedSamplesIfNeeded(frames, prefix: "\(asset.rawValue)\(suffix)", sampleDir: options.sampleDir)
                        let loopSec = Double(frames.reduce(0) { $0 + $1.durationMs }) / 1000.0
                        logAsset(outURL, frames: frames.count, durationSec: loopSec, elapsed: CFAbsoluteTimeGetCurrent() - t0)

                    case .toolPalette:
                        let frames = try ShowcaseAnimatedScenes.renderToolPaletteFrames(language: lang)
                        try encoder.encodeAnimated(frames: frames, to: outURL, quality: options.animQuality)
                        try dumpAnimatedSamplesIfNeeded(frames, prefix: "\(asset.rawValue)\(suffix)", sampleDir: options.sampleDir)
                        let loopSec = Double(frames.reduce(0) { $0 + $1.durationMs }) / 1000.0
                        logAsset(outURL, frames: frames.count, durationSec: loopSec, elapsed: CFAbsoluteTimeGetCurrent() - t0)
                    }
                }
            }

            print("Showcase generation complete: \(options.outputDir.path)")
            return 0
        } catch {
            fputs("Showcase render failed: \(error.localizedDescription)\n", stderr)
            return 1
        }
    }

    // MARK: - CLI Argument Parsing

    private static func parseOptions(_ arguments: [String]) -> Options {
        var opts = Options(outputDir: URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("docs/assets"))
        var i = 1
        while i < arguments.count {
            let token = arguments[i]
            switch token {
            case "--out", "-o":
                if i + 1 < arguments.count {
                    opts.outputDir = URL(fileURLWithPath: (arguments[i + 1] as NSString).expandingTildeInPath)
                    i += 2
                } else { i += 1 }
            case "--lang":
                if i + 1 < arguments.count {
                    let val = arguments[i + 1].lowercased()
                    switch val {
                    case "zh", "zh-hans", "cn": opts.languages = [.zhHans]
                    case "en": opts.languages = [.en]
                    default: opts.languages = [.zhHans, .en]
                    }
                    i += 2
                } else { i += 1 }
            case "--only":
                if i + 1 < arguments.count {
                    let names = arguments[i + 1].split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
                    let parsed = names.compactMap(AssetKind.init(rawValue:))
                    if !parsed.isEmpty { opts.assets = parsed }
                    i += 2
                } else { i += 1 }
            case "--dump-samples":
                if i + 1 < arguments.count {
                    opts.sampleDir = URL(fileURLWithPath: (arguments[i + 1] as NSString).expandingTildeInPath)
                    i += 2
                } else { i += 1 }
            case "--quality":
                if i + 1 < arguments.count, let q = Int(arguments[i + 1]) {
                    opts.animQuality = max(40, min(100, q))
                    i += 2
                } else { i += 1 }
            default:
                i += 1
            }
        }
        return opts
    }

    private static func findBinary(name: String, envKey: String) throws -> String {
        let candidates = [
            ProcessInfo.processInfo.environment[envKey],
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)",
        ].compactMap { $0 }

        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        throw NSError(
            domain: "KeymoteShowcase",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "\(name) not found. Install webp via `brew install webp`."]
        )
    }

    private static func logAsset(_ url: URL, frames: Int, durationSec: Double?, elapsed: Double) {
        let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        let kb = Double(bytes) / 1024.0
        if let durationSec {
            print(String(format: "  ✓ %-28s %6.1f KB  (%d frames, %.2fs loop, rendered in %.2fs)", (url.lastPathComponent as NSString).utf8String!, kb, frames, durationSec, elapsed))
        } else {
            print(String(format: "  ✓ %-28s %6.1f KB  (static, rendered in %.2fs)", (url.lastPathComponent as NSString).utf8String!, kb, elapsed))
        }
    }

    private static func dumpStaticSampleIfNeeded(_ cg: CGImage, name: String, sampleDir: URL?) throws {
        guard let sampleDir else { return }
        try WebPEncoder.writePNG(cg, to: sampleDir.appendingPathComponent("\(name).png"))
    }

    private static func dumpAnimatedSamplesIfNeeded(_ frames: [ShowcaseFrame], prefix: String, sampleDir: URL?) throws {
        guard let sampleDir else { return }
        for frame in frames {
            guard let tag = frame.sampleTag else { continue }
            try WebPEncoder.writePNG(frame.image, to: sampleDir.appendingPathComponent("\(prefix)_\(tag).png"))
        }
    }

    // MARK: - Synthetic State Builders (Zero Hardware / Zero UserDefaults Side Effects)

    static func makeShowcaseSnapshot(
        profile: KeymoteProfile,
        language: ResolvedLanguage,
        showOverview: Bool = false,
        overviewTarget: OverviewTarget = .layer(.window),
        selectedVoiceSource: VoiceMicSource = .remoteMic
    ) -> RuntimeStateSnapshot {
        var engine = KeymoteEngine(profile: profile)
        if showOverview {
            _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: 1_000_000)))
            _ = engine.handle(.timerFired(.hold, atNs: 350_000_000))
            _ = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: 360_000_000)))
            if case .layer(let targetID) = overviewTarget, targetID != .window {
                // Keep window as default overview highlight when requested
            }
        }

        let isZH = (language == .zhHans)
        let builtInMic = AudioInputDeviceInfo(
            uid: "BuiltInMicrophoneDevice",
            name: isZH ? "MacBook Pro 麦克风" : "MacBook Pro Microphone",
            transport: .builtIn,
            inputChannelCount: 1,
            outputChannelCount: 0,
            sampleRate: 48_000,
            isDefaultInput: true
        )
        let glassesMic = AudioInputDeviceInfo(
            uid: "bt-audio-glasses-2",
            name: isZH ? "米家智能音频眼镜 2" : "Mijia Audio Glasses 2",
            transport: .bluetooth,
            inputChannelCount: 1,
            outputChannelCount: 0,
            sampleRate: 16_000,
            isDefaultInput: false
        )
        let keymoteMic = AudioInputDeviceInfo(
            uid: VirtualMicDriverSpec.deviceUID,
            name: VirtualMicDriverSpec.deviceName,
            transport: .usb,
            inputChannelCount: 2,
            outputChannelCount: 2,
            sampleRate: 48_000,
            isDefaultInput: false
        )

        let voice = VoiceSessionSnapshot(
            config: VoiceMicConfig(
                selectedSource: selectedVoiceSource,
                routingMode: .scopedDefaultSwitch,
                fallbackToSystemWhenUnavailable: true,
                remoteMicGainPercent: 100
            ),
            availableInputs: [builtInMic, glassesMic, keymoteMic],
            activeVirtualMic: keymoteMic,
            isKeymoteDriverInstalled: true,
            bleState: .ready(sampleRate: 16_000, frameSize: 120),
            battery: RC003BatteryStatus(levelPercent: 90, powerState: .charging)
        )

        let fakeConfigURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("keymote-showcase/config.jsonc")
        let configSnap = ConfigStateSnapshot(
            configFileURL: fakeConfigURL,
            isCustomFilePresent: true,
            isUsingBuiltinDefault: false,
            hasLoadErrors: false,
            allowExternalCommands: false
        )

        let device = RC003DeviceInfo(
            modelNumber: "RC003",
            manufacturer: "Xiaomi",
            firmwareRevision: "2671",
            hardwareRevision: "1.0",
            reportIntervalMicros: 7_500
        )

        let permissions = PermissionSnapshot(
            inputMonitoring: true,
            accessibility: true,
            bluetooth: .authorized
        )

        return RuntimeStateSnapshot(
            device: device,
            permissions: permissions,
            shieldActive: true,
            statusMessage: L10n.tr("hid.connected", "RC003", "2671"),
            statusIsAlert: false,
            hud: engine.hudSnapshot,
            hudConfig: profile.hud,
            voice: voice,
            config: configSnap,
            frontmostBundleID: "com.apple.Safari"
        )
    }

    // MARK: - Static Asset 1: Full-Screen Overview (1280×720 @2x = 2560×1440, 16:9)

    private static func renderOverview(language: ResolvedLanguage) throws -> CGImage {
        let profile = KeymoteProfile.builtinDefault()
        let snap = makeShowcaseSnapshot(profile: profile, language: language, showOverview: true)
        let appVM = AppViewModel(showcaseSnapshot: snap, profile: profile, language: language)

        let canvasSize = CGSize(width: 1280, height: 720)
        let scene = ZStack {
            ShowcasePaperDesktopBackdrop(
                size: canvasSize,
                language: language,
                showBackgroundWindows: true,
                highlightMenuBarIcon: false
            )
            OverviewOverlayView(viewModel: appVM)
                .frame(width: canvasSize.width, height: canvasSize.height)
        }
        .overlay(
            Rectangle()
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
        .frame(width: canvasSize.width, height: canvasSize.height)
        .clipped()
        .environment(\.locale, language.locale)
        .transaction { $0.disablesAnimations = true }

        return try renderSwiftUI(scene, size: canvasSize, scale: 2.0)
    }

    // MARK: - Static Asset 2: Native CrAnE Settings Window (1160×760 @2x = 2320×1520)

    private static func renderSettings(language: ResolvedLanguage) throws -> CGImage {
        let profile = KeymoteProfile.builtinDefault()
        let snap = makeShowcaseSnapshot(profile: profile, language: language)
        let appVM = AppViewModel(showcaseSnapshot: snap, profile: profile, language: language)
        let settingsVM = SettingsViewModel(appViewModel: appVM)
        settingsVM.selectedTab = .layersAndKeys
        settingsVM.isLayersSectionExpanded = true
        settingsVM.isToolsSectionExpanded = true
        settingsVM.selectedLayerID = .window
        settingsVM.selectedKeyID = .ok
        settingsVM.autoSaveStatus = .saved(Date())

        let winSize = CGSize(width: 1080, height: 700)
        let settingsContent = SettingsRootView(viewModel: settingsVM)
            .frame(width: winSize.width, height: winSize.height)
            .environment(\.colorScheme, .light)
            .environment(\.locale, language.locale)
            .transaction { $0.disablesAnimations = true }

        let settingsWindowImage = try renderAppKitHosted(settingsContent, size: winSize, scale: 2.0)

        let canvasSize = CGSize(width: 1160, height: 760)
        let framed = ZStack {
            // Subtle CrAnE warm-neutral drafting matte
            Color(white: 0.865)
            ShowcaseDotPattern(spacing: 28, dotColor: Color.black.opacity(0.055))

            // Authentic macOS window container with soft ambient shadow + traffic lights
            ZStack(alignment: .topLeading) {
                Image(nsImage: NSImage(cgImage: settingsWindowImage, size: winSize))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: winSize.width, height: winSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.14), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.20), radius: 26, x: 0, y: 14)
                    .shadow(color: Color.black.opacity(0.07), radius: 4, x: 0, y: 1)

                // macOS standard traffic lights centered in .fullSizeContentView titlebar clearance
                HStack(spacing: 8) {
                    macTrafficLight(Color(red: 1.0, green: 0.373, blue: 0.341))
                    macTrafficLight(Color(red: 0.996, green: 0.737, blue: 0.180))
                    macTrafficLight(Color(red: 0.157, green: 0.784, blue: 0.251))
                }
                .padding(.leading, 14)
                .padding(.top, 13)
            }
        }
        .overlay(
            Rectangle()
                .strokeBorder(Color.black.opacity(0.10), lineWidth: 1)
        )
        .frame(width: canvasSize.width, height: canvasSize.height)
        .clipped()

        return try renderSwiftUI(framed, size: canvasSize, scale: 2.0)
    }

    private static func macTrafficLight(_ color: Color) -> some View {
        Circle()
            .fill(color)
            .frame(width: 11.5, height: 11.5)
            .overlay(
                Circle()
                    .strokeBorder(Color.black.opacity(0.14), lineWidth: 0.6)
            )
    }

    // MARK: - Static Asset 3: Menu Bar Control Center & Multi-Source Voice (960×628 @2x)

    private static func renderMenuBarVoice(language: ResolvedLanguage) throws -> CGImage {
        let profile = KeymoteProfile.builtinDefault()
        let snap = makeShowcaseSnapshot(
            profile: profile,
            language: language,
            selectedVoiceSource: .remoteMic
        )
        let appVM = AppViewModel(showcaseSnapshot: snap, profile: profile, language: language)

        let popoverRoot = MenuBarPopoverView(viewModel: appVM, onOpenSettings: { _ in })
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.colorScheme, .light)
            .environment(\.locale, language.locale)
            .transaction { $0.disablesAnimations = true }

        // Measure exact intrinsic height of MenuBarPopoverView at width 316
        let measuredHeight = measureAppKitHostedHeight(popoverRoot, width: 316)
        let popoverSize = CGSize(width: 316, height: ceil(measuredHeight))
        let popoverCG = try renderAppKitHosted(
            popoverRoot.frame(width: popoverSize.width, height: popoverSize.height),
            size: popoverSize,
            scale: 2.0
        )

        // Render real floating HUD pill preview showing active Remote Mic / Layer status
        let pillBanner = HUDPillBannerModel()
        pillBanner.text = L10n.tr("hud.pill.voiceSource", VoiceMicSource.remoteMic.shortLabel)
        pillBanner.isWarning = false

        let canvasSize = CGSize(width: 960, height: 628)
        let menuIconCenterX = ShowcasePaperDesktopBackdrop.defaultMenuIconCenterX(forCanvasWidth: canvasSize.width)
        let popoverRightMargin: CGFloat = 24
        let popoverCenterX: CGFloat = canvasSize.width - popoverRightMargin - popoverSize.width / 2
        let caretOffsetX: CGFloat = menuIconCenterX - popoverCenterX
        let popoverTopY: CGFloat = 40

        let scene = ZStack(alignment: .topLeading) {
            ShowcasePaperDesktopBackdrop(
                size: canvasSize,
                language: language,
                showBackgroundWindows: true,
                highlightMenuBarIcon: true,
                keymoteMenuIconCenterX: menuIconCenterX
            )

            // Bottom-center floating HUD pill preview (real LayerPillRootView at default `bottom` alignment)
            VStack {
                Spacer()
                LayerPillRootView(viewModel: appVM, bannerModel: pillBanner)
                    .frame(width: canvasSize.width, height: 116)
                    .padding(.bottom, 4)
            }

            // macOS NSPopover arrow + real MenuBarPopoverView aligned directly under Keymote menu bar mark
            ZStack(alignment: .top) {
                Image(nsImage: NSImage(cgImage: popoverCG, size: popoverSize))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: popoverSize.width, height: popoverSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.14), lineWidth: 0.85)
                    )
                    .shadow(color: Color.black.opacity(0.22), radius: 22, x: 0, y: 12)
                    .shadow(color: Color.black.opacity(0.08), radius: 3, x: 0, y: 1)
                    .padding(.top, 10)

                // Seamless caret: filled triangle overlaps top hairline by 1.5pt, only two sloped legs stroked
                ZStack {
                    ShowcasePopoverCaret()
                        .fill(KM.PopoverPalette.light.canvas)
                    ShowcasePopoverCaretLegs()
                        .stroke(Color.black.opacity(0.15), style: StrokeStyle(lineWidth: 0.85, lineCap: .round, lineJoin: .round))
                }
                .frame(width: 22, height: 11.5)
                .offset(x: caretOffsetX)
            }
            .position(
                x: popoverCenterX,
                y: popoverTopY + (popoverSize.height + 10) / 2
            )
        }
        .overlay(
            Rectangle()
                .strokeBorder(Color.black.opacity(0.12), lineWidth: 1)
        )
        .frame(width: canvasSize.width, height: canvasSize.height)
        .clipped()
        .environment(\.locale, language.locale)
        .transaction { $0.disablesAnimations = true }

        return try renderSwiftUI(scene, size: canvasSize, scale: 2.0)
    }

    // MARK: - Offscreen Rendering Engines

    /// Fast synchronous offscreen capture for pure SwiftUI views (`ImageRenderer`, ~4–8ms/frame).
    static func renderSwiftUI<V: View>(_ view: V, size: CGSize, scale: CGFloat) throws -> CGImage {
        let renderer = ImageRenderer(
            content: view
                .frame(width: size.width, height: size.height)
                .transaction { $0.disablesAnimations = true }
        )
        renderer.proposedSize = ProposedViewSize(size)
        renderer.scale = scale
        renderer.isOpaque = true
        guard let cg = renderer.cgImage else {
            throw NSError(
                domain: "KeymoteShowcase",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "ImageRenderer failed to produce CGImage"]
            )
        }
        return cg
    }

    /// Full AppKit-backed offscreen capture via unshown `NSWindow` + `NSHostingView`
    /// (supports `NSViewRepresentable` such as `KMScrollView`, `NSTextField`, and `Menu`).
    static func renderAppKitHosted<V: View>(_ view: V, size: CGSize, scale: CGFloat) throws -> CGImage {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSAppearance(named: .aqua)

        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: size.width, height: size.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .aqua)
        window.isOpaque = true
        window.backgroundColor = NSColor(white: 0.933, alpha: 1.0)
        window.contentView = host
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))

        let pixelW = Int((size.width * scale).rounded())
        let pixelH = Int((size.height * scale).rounded())
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw NSError(domain: "KeymoteShowcase", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate NSBitmapImageRep"])
        }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)

        guard let cg = rep.cgImage else {
            throw NSError(domain: "KeymoteShowcase", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to extract CGImage from NSBitmapImageRep"])
        }
        return cg
    }

    static func measureAppKitHostedHeight<V: View>(_ view: V, width: CGFloat) -> CGFloat {
        let host = NSHostingView(rootView: view.frame(width: width))
        host.appearance = NSAppearance(named: .aqua)
        host.frame = NSRect(x: 0, y: 0, width: width, height: 1000)
        host.layoutSubtreeIfNeeded()
        let fit = host.fittingSize
        return max(320, min(580, fit.height))
    }
}

// MARK: - Animated Frame Container & WebP Encoder

struct ShowcaseFrame {
    let image: CGImage
    let durationMs: Int
    let sampleTag: String?

    init(image: CGImage, durationMs: Int, sampleTag: String? = nil) {
        self.image = image
        self.durationMs = max(20, durationMs)
        self.sampleTag = sampleTag
    }
}

struct WebPEncoder {
    let cwebpBin: String
    let img2webpBin: String

    func encodeStatic(cgImage: CGImage, to outputURL: URL, quality: Int) throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("keymote-webp-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let pngURL = tmpDir.appendingPathComponent("frame.png")
        try Self.writePNG(cgImage, to: pngURL)

        try runProcess(
            executable: cwebpBin,
            arguments: [
                "-quiet",
                "-q", String(quality),
                "-m", "6",
                "-sharp_yuv",
                pngURL.path,
                "-o", outputURL.path,
            ]
        )
    }

    func encodeAnimated(frames: [ShowcaseFrame], to outputURL: URL, quality: Int) throws {
        guard !frames.isEmpty else { return }
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("keymote-anim-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        var args: [String] = [
            "-loop", "0",
            "-min_size",
            "-kmin", "12",
            "-kmax", "60",
            "-lossy",
            "-q", String(quality),
            "-m", "5",
        ]

        for (idx, frame) in frames.enumerated() {
            let pngURL = tmpDir.appendingPathComponent(String(format: "frame_%04d.png", idx))
            try Self.writePNG(frame.image, to: pngURL)
            args.append(contentsOf: ["-d", String(frame.durationMs), pngURL.path])
        }
        args.append(contentsOf: ["-o", outputURL.path])

        try runProcess(executable: img2webpBin, arguments: args)
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "KeymoteShowcase", code: 5, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
        }
        try data.write(to: url)
    }

    private func runProcess(executable: String, arguments: [String]) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = Pipe()
        try proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(decoding: errData, as: UTF8.self)
            throw NSError(
                domain: "KeymoteShowcase",
                code: Int(proc.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: "\(executable) exited \(proc.terminationStatus): \(errText)"]
            )
        }
    }
}

// MARK: - Shared CrAnE Desktop, Popover Caret, Cursor & Remote Key Pill Components

struct ShowcaseDotPattern: View {
    var spacing: CGFloat = 30
    var dotColor: Color = Color.black.opacity(0.055)

    var body: some View {
        Canvas { context, size in
            var y: CGFloat = 18
            while y < size.height {
                var x: CGFloat = 20
                while x < size.width {
                    context.fill(
                        Path(CGRect(x: x, y: y, width: 1.5, height: 1.5)),
                        with: .color(dotColor)
                    )
                    x += spacing
                }
                y += spacing
            }
        }
    }
}

struct ShowcasePopoverCaret: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct ShowcasePopoverCaretLegs: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + 0.5, y: rect.maxY - 1.0))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.minY + 0.5))
        p.addLine(to: CGPoint(x: rect.maxX - 0.5, y: rect.maxY - 1.0))
        return p
    }
}

struct ShowcasePaperDesktopBackdrop: View {
    let size: CGSize
    let language: ResolvedLanguage
    var showBackgroundWindows: Bool = true
    var highlightMenuBarIcon: Bool = false
    var keymoteMenuIconCenterX: CGFloat? = nil

    private var isZH: Bool { language == .zhHans }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Flat CrAnE #EEEEEE paper desktop with subtle sparse dot matrix
            Color(white: 0.925)
            ShowcaseDotPattern(spacing: 32, dotColor: Color.black.opacity(0.05))

            // Calm monochrome background macOS windows for visual depth
            if showBackgroundWindows {
                backgroundWindowCard(
                    title: isZH ? "Safari — Keymote 文档" : "Safari — Keymote Docs",
                    width: size.width * 0.56,
                    height: size.height * 0.72,
                    lines: isZH
                        ? ["Keymote · 单手无线控制", "严格 1KRO 独立层引擎", "网格指针 · 虚拟键盘 · 工具盘"]
                        : ["Keymote · One-Handed Control", "Strict 1KRO Independent Layers", "Grid Pointer · Virtual Keyboard · Palette"]
                )
                .offset(x: 42, y: 58)

                backgroundWindowCard(
                    title: isZH ? "备忘录 — 发布清单" : "Notes — Release Notes",
                    width: size.width * 0.40,
                    height: size.height * 0.56,
                    lines: isZH
                        ? ["• 3 层开箱默认预设", "• 四大内置交互工具", "• 零依赖 JSONC 热重载"]
                        : ["• 3-layer built-in preset", "• 4 built-in interactive tools", "• Zero-dependency JSONC hot-reload"]
                )
                .offset(x: size.width * 0.52, y: 126)
            }

            // Authentic macOS 28pt Menu Bar
            macMenuBar
        }
        .frame(width: size.width, height: size.height)
    }

    static func defaultMenuIconCenterX(forCanvasWidth width: CGFloat) -> CGFloat {
        width - 162
    }

    private var macMenuBar: some View {
        let barHeight: CGFloat = 28
        let rightIconX = keymoteMenuIconCenterX ?? Self.defaultMenuIconCenterX(forCanvasWidth: size.width)

        return ZStack(alignment: .leading) {
            Rectangle()
                .fill(Color(white: 0.972))
                .frame(width: size.width, height: barHeight)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Color.black.opacity(0.10))
                        .frame(height: 0.75)
                }

            // Left: monochrome app menu
            HStack(spacing: 14) {
                Circle()
                    .fill(Color(white: 0.14))
                    .frame(width: 9, height: 9)

                Text("Safari")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(white: 0.10))

                ForEach(isZH ? ["文件", "编辑", "显示", "窗口"] : ["File", "Edit", "View", "Window"], id: \.self) { label in
                    Text(label)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Color(white: 0.34))
                }
            }
            .padding(.leading, 16)

            // Right: Keymote status item + system status cluster
            ZStack {
                if highlightMenuBarIcon {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.black.opacity(0.11))
                        .frame(width: 28, height: 22)
                }
                KeymoteMarkIcon(size: 15, connected: true)
                    .foregroundStyle(Color(white: 0.10))
            }
            .position(x: rightIconX, y: barHeight / 2)

            HStack(spacing: 12) {
                Image(systemName: "wifi")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color(white: 0.22))
                    .frame(width: 16)
                Image(systemName: "switch.2")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(white: 0.22))
                    .frame(width: 16)
                Text(isZH ? "周五 10:24" : "Fri 10:24")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color(white: 0.18))
                    .lineLimit(1)
                    .fixedSize()
                    .frame(width: 66, alignment: .trailing)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 16)
        }
        .frame(width: size.width, height: barHeight)
    }

    private func backgroundWindowCard(
        title: String,
        width: CGFloat,
        height: CGFloat,
        lines: [String]
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Minimal macOS title bar
            HStack(spacing: 6) {
                Circle().fill(Color(white: 0.80)).frame(width: 9, height: 9)
                Circle().fill(Color(white: 0.80)).frame(width: 9, height: 9)
                Circle().fill(Color(white: 0.80)).frame(width: 9, height: 9)
                Spacer()
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(white: 0.44))
                Spacer()
                Color.clear.frame(width: 39, height: 9)
            }
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Color(white: 0.955))

            Rectangle()
                .fill(Color.black.opacity(0.07))
                .frame(height: 0.75)

            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(lines.enumerated()), id: \.offset) { idx, text in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(text)
                            .font(.system(size: idx == 0 ? 15 : 12.5, weight: idx == 0 ? .semibold : .regular))
                            .foregroundStyle(Color(white: idx == 0 ? 0.22 : 0.44))
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(Color.black.opacity(0.055))
                            .frame(width: width * (idx == 0 ? 0.56 : 0.72), height: 7)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(20)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .background(Color(white: 0.985))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.black.opacity(0.09), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.07), radius: 14, x: 0, y: 6)
    }
}

/// Compact floating pill displaying the active RC003 physical key gesture during animated demos.
struct ShowcaseRemoteKeyPill: View {
    let gestureTag: String?
    let keys: [KeyID]
    let actionLabel: String
    var pressed: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            // Miniature remote badge
            HStack(spacing: 4) {
                KeymoteMarkIcon(size: 11, outline: true)
                    .foregroundStyle(KM.Overlay.inkSecondary)
                Text("RC003")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(KM.Overlay.inkSecondary)
            }

            Rectangle()
                .fill(KM.Overlay.lineSubtle)
                .frame(width: 1, height: 13)

            if let gestureTag, !gestureTag.isEmpty {
                Text(gestureTag)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(pressed ? KM.Overlay.emphasisInk : KM.Overlay.inkSecondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(pressed ? KM.Overlay.emphasisFill : KM.Overlay.surfaceWellActive)
                    )
            }

            HStack(spacing: 4) {
                ForEach(Array(keys.enumerated()), id: \.offset) { idx, key in
                    let isLast = (idx == keys.count - 1)
                    let active = pressed && isLast
                    RC003KeyIcon(key: key, size: 12)
                        .foregroundStyle(active ? KM.Overlay.emphasisInk : KM.Overlay.inkPrimary)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(active ? KM.Overlay.emphasisFill : KM.Overlay.surfaceWellActive)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(active ? KM.Overlay.emphasisFill : KM.Overlay.lineDefault, lineWidth: 0.8)
                                )
                        )
                }
            }

            if !actionLabel.isEmpty {
                Text(actionLabel)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(KM.Overlay.inkPrimary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(KM.Overlay.surfaceBase)
                .shadow(color: Color.black.opacity(0.22), radius: 12, x: 0, y: 4)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(KM.Overlay.lineDefault, lineWidth: 0.9)
                )
        )
    }
}

/// Crisp vector macOS-style arrow cursor + optional monochrome click ripple.
struct ShowcasePointerOverlay: View {
    let position: CGPoint
    var grabbing: Bool = false
    var ripple: (point: CGPoint, progress: CGFloat, isRightClick: Bool)? = nil

    var body: some View {
        Canvas { context, _ in
            if let ripple {
                let p = max(0, min(1, ripple.progress))
                let radius = 6 + p * 26
                let alpha = (1 - p) * 0.72
                let rect = CGRect(
                    x: ripple.point.x - radius,
                    y: ripple.point.y - radius,
                    width: radius * 2,
                    height: radius * 2
                )
                context.stroke(
                    Path(ellipseIn: rect),
                    with: .color(Color.black.opacity(alpha)),
                    style: StrokeStyle(
                        lineWidth: 2.0 * (1 - p * 0.4),
                        dash: ripple.isRightClick ? [4, 3] : []
                    )
                )
                if p < 0.45 {
                    let dotR: CGFloat = 3.5 * (1 - p)
                    context.fill(
                        Path(ellipseIn: CGRect(x: ripple.point.x - dotR, y: ripple.point.y - dotR, width: dotR * 2, height: dotR * 2)),
                        with: .color(Color.black.opacity(0.55 * (1 - p)))
                    )
                }
            }

            // Crisp macOS pointer arrow anchored at exact hotspot `position`
            let x = position.x
            let y = position.y
            var arrow = Path()
            arrow.move(to: CGPoint(x: x, y: y))
            arrow.addLine(to: CGPoint(x: x, y: y + 19.5))
            arrow.addLine(to: CGPoint(x: x + 4.8, y: y + 15.2))
            arrow.addLine(to: CGPoint(x: x + 8.3, y: y + 22.0))
            arrow.addLine(to: CGPoint(x: x + 11.2, y: y + 20.5))
            arrow.addLine(to: CGPoint(x: x + 7.7, y: y + 13.8))
            arrow.addLine(to: CGPoint(x: x + 13.8, y: y + 13.8))
            arrow.closeSubpath()

            var shadowCtx = context
            shadowCtx.addFilter(.shadow(color: Color.black.opacity(0.32), radius: 2.5, x: 0, y: 1.5))
            shadowCtx.fill(arrow, with: .color(grabbing ? Color(white: 0.16) : Color(white: 0.08)))
            shadowCtx.stroke(
                arrow,
                with: .color(.white),
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
            )
        }
        .allowsHitTesting(false)
    }
}
