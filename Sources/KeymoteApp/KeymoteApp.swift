import AppKit
import Darwin
import Foundation
import KeymoteCore
import KeymoteMac

@MainActor
final class KeymoteAppDelegate: NSObject, NSApplicationDelegate {
    private let viewModel = AppViewModel()
    private var statusBarController: StatusBarController?
    private var settingsWindowController: SettingsWindowController?
    private var hudController: HUDWindowController?
    private var gridPointerController: GridPointerController?
    private var virtualKeyboardController: VirtualKeyboardController?
    private var toolPaletteController: ToolPaletteController?
    private var appSwitcherController: AppSwitcherController?
    private var toolCoordinator: ToolCoordinator?
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        installMinimalMainMenu()

        let settings = SettingsWindowController(appViewModel: viewModel)
        settingsWindowController = settings

        let statusBar = StatusBarController(viewModel: viewModel) { [weak settings] tab in
            settings?.show(initialTab: tab)
        }
        statusBarController = statusBar
        hudController = HUDWindowController(viewModel: viewModel)

        viewModel.runtime.setOpenSettingsHandler { [weak settings] target in
            Task { @MainActor [weak settings] in
                settings?.show(overviewTarget: target)
            }
        }

        viewModel.onLanguageChanged = { [weak self, weak settings, weak statusBar] in
            self?.installMinimalMainMenu()
            settings?.refreshLocalization()
            statusBar?.refreshLocalization()
        }

        let initialProfile = viewModel.runtime.currentProfile
        let gridTool = GridPointerController(runtime: viewModel.runtime, config: initialProfile.gridPointer)
        let virtualKeyboardTool = VirtualKeyboardController(runtime: viewModel.runtime, config: initialProfile.virtualKeyboard)
        let toolPaletteTool = ToolPaletteController(runtime: viewModel.runtime, config: initialProfile.toolPalette)
        let appSwitcherTool = AppSwitcherController(runtime: viewModel.runtime, config: initialProfile.appSwitcher)
        let coordinator = ToolCoordinator(handlers: [
            .gridPointer: gridTool,
            .virtualKeyboard: virtualKeyboardTool,
            .toolPalette: toolPaletteTool,
            .appSwitcher: appSwitcherTool,
        ])
        gridPointerController = gridTool
        virtualKeyboardController = virtualKeyboardTool
        toolPaletteController = toolPaletteTool
        appSwitcherController = appSwitcherTool
        toolCoordinator = coordinator
        viewModel.runtime.setToolRouter(coordinator)

        installSignalHandlers()

        viewModel.start()
        viewModel.scheduleStartupUpdateCheckIfEnabled()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Closing Settings via ⌘W or the close button returns Keymote to background menu-bar mode; only ⌘Q quits.
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindowController?.show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        viewModel.shutdown()
    }

    @objc private func openSettingsMenuAction(_ sender: Any?) {
        settingsWindowController?.show()
    }

    @objc private func undoSettingsMenuAction(_ sender: Any?) {
        if let textView = NSApp.keyWindow?.firstResponder as? NSTextView,
           textView.undoManager?.canUndo == true {
            textView.undoManager?.undo()
            return
        }
        if let settingsWindowController, settingsWindowController.performUndoIfActive() {
            return
        }
        NSApp.sendAction(Selector(("undo:")), to: nil, from: sender)
    }

    @objc private func redoSettingsMenuAction(_ sender: Any?) {
        if let textView = NSApp.keyWindow?.firstResponder as? NSTextView,
           textView.undoManager?.canRedo == true {
            textView.undoManager?.redo()
            return
        }
        if let settingsWindowController, settingsWindowController.performRedoIfActive() {
            return
        }
        NSApp.sendAction(Selector(("redo:")), to: nil, from: sender)
    }

    /// Registers a minimal `NSApp.mainMenu` so `⌘C/⌘V/⌘X/⌘A/⌘Z/⇧⌘Z/⌘W/⌘,` work properly inside
    /// standard Settings windows even while running under `.accessory` (`LSUIElement = true`).
    private func installMinimalMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Keymote")
        let prefsItem = NSMenuItem(title: L10n.tr("menu.settings"), action: #selector(openSettingsMenuAction(_:)), keyEquivalent: ",")
        prefsItem.target = self
        appMenu.addItem(prefsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: L10n.tr("menu.hide"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: L10n.tr("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Edit Menu (enables standard copy/paste/select-all in TextFields + Undo/Redo in Settings)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: L10n.tr("menu.edit"))
        let undoItem = NSMenuItem(title: L10n.tr("menu.undo"), action: #selector(undoSettingsMenuAction(_:)), keyEquivalent: "z")
        undoItem.target = self
        editMenu.addItem(undoItem)
        let redoItem = NSMenuItem(title: L10n.tr("menu.redo"), action: #selector(redoSettingsMenuAction(_:)), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        redoItem.target = self
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: L10n.tr("menu.cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: L10n.tr("menu.copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: L10n.tr("menu.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: L10n.tr("menu.selectAll"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // Window Menu (enables ⌘W close window)
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: L10n.tr("menu.window"))
        windowMenu.addItem(NSMenuItem(title: L10n.tr("menu.closeWindow"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        windowMenu.addItem(NSMenuItem(title: L10n.tr("menu.minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func installSignalHandlers() {
        for sig in [SIGINT, SIGTERM] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { [weak self] in
                self?.viewModel.shutdown()
                NSApp.terminate(nil)
            }
            src.resume()
            signalSources.append(src)
        }
    }
}

enum KeymoteSelfTest {
    static func run() -> Int32 {
        let keymap = DefaultKeymap.make()

        // 1. Codable round-trip verification
        do {
            let data = try JSONEncoder().encode(keymap)
            let decoded = try JSONDecoder().decode(Keymap.self, from: data)
            guard decoded == keymap else {
                fputs("Self-test failed: Keymap JSON round-trip mismatch\n", stderr)
                return 1
            }
        } catch {
            fputs("Self-test failed: Keymap JSON error: \(error)\n", stderr)
            return 1
        }

        // 2. Core engine smoke test (OK tap left-click / doubleTap Return, D-pad continuous pointer)
        var engine = KeymoteEngine(keymap: keymap)
        let okDown = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: 10_000_000)))
        guard okDown.effects == [.scheduleTimer(.hold, fireAtNs: 250_000_000)] else {
            fputs("Self-test failed: OK down schedule mismatch\n", stderr)
            return 1
        }
        let okUp = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: 60_000_000)))
        guard okUp.effects == [.cancelTimer(.hold), .scheduleTimer(.doubleTap, fireAtNs: 290_000_000)] else {
            fputs("Self-test failed: OK tap schedule mismatch\n", stderr)
            return 1
        }
        let okTapFire = engine.handle(.timerFired(.doubleTap, atNs: 290_000_000))
        guard okTapFire.effects == [.performAction(.mouseClick(.left))] else {
            fputs("Self-test failed: OK tap fire mismatch\n", stderr)
            return 1
        }
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: 350_000_000)))
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: 390_000_000)))
        let okDouble = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: 460_000_000)))
        guard okDouble.effects == [.cancelTimer(.doubleTap), .performAction(.keyChord(KeyChord(key: .return)))] else {
            fputs("Self-test failed: OK double-tap mismatch\n", stderr)
            return 1
        }
        _ = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: 500_000_000)))

        let upDown = engine.handle(.keyEdge(.init(key: .up, kind: .down, timestampNs: 600_000_000)))
        guard upDown.effects == [.scheduleTimer(.hold, fireAtNs: 780_000_000)] else {
            fputs("Self-test failed: Up down schedule mismatch\n", stderr)
            return 1
        }
        let upHold = engine.handle(.timerFired(.hold, atNs: 780_000_000))
        guard upHold.effects == [.beginContinuous(.movePointer(.up))] else {
            fputs("Self-test failed: Up pointer start mismatch\n", stderr)
            return 1
        }
        let upEnd = engine.handle(.keyEdge(.init(key: .up, kind: .up, timestampNs: 900_000_000)))
        guard upEnd.effects == [.endContinuous(.movePointer(.up))] else {
            fputs("Self-test failed: Up pointer end mismatch\n", stderr)
            return 1
        }
        // Verify 3-layer default switch (Window -> Tab -> Media -> Window) and Media 0ms system volume repeat
        _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: 920_000_000)))
        let toTab = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: 935_000_000)))
        _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: 945_000_000)))
        let toMedia = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: 960_000_000)))
        let mediaVolDown = engine.handle(.keyEdge(.init(key: .volUp, kind: .down, timestampNs: 970_000_000)))
        _ = engine.handle(.keyEdge(.init(key: .volUp, kind: .up, timestampNs: 980_000_000)))
        _ = engine.handle(.keyEdge(.init(key: .power, kind: .down, timestampNs: 985_000_000)))
        let backToWindow = engine.handle(.keyEdge(.init(key: .power, kind: .up, timestampNs: 990_000_000)))
        guard toTab.hud.activeLayerID == .tab,
              toMedia.hud.activeLayerID == .media,
              mediaVolDown.effects.first == .performAction(.mediaKey(.volumeUp)),
              backToWindow.hud.activeLayerID == .window else {
            fputs("Self-test failed: Default 3-layer Window->Tab->Media switch or Media volume mismatch\n", stderr)
            return 1
        }

        // Verify unified 30s idle auto-dismiss for overlays (Virtual Keyboard via TV tap + Tool Palette via TV doubleTap)
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: 1_000_000_000)))
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: 1_040_000_000)))
        let vkOpen = engine.handle(.timerFired(.doubleTap, atNs: 1_240_000_000))
        let vkIdle = engine.handle(.timerFired(.overlayIdle, atNs: 31_240_000_000))
        guard vkOpen.effects.contains(.scheduleTimer(.overlayIdle, fireAtNs: 31_240_000_000)),
              vkIdle.effects == [.closeTool(.virtualKeyboard)],
              vkIdle.hud.activeToolID == nil else {
            fputs("Self-test failed: 30s overlay idle auto-dismiss mismatch\n", stderr)
            return 1
        }

        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: 32_000_000_000)))
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: 32_040_000_000)))
        let paletteOpen = engine.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: 32_120_000_000)))
        _ = engine.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: 32_160_000_000)))
        _ = engine.handle(.closeTool(atNs: 32_200_000_000))
        guard paletteOpen.effects.contains(.openTool(.toolPalette)),
              paletteOpen.hud.activeToolID == .toolPalette else {
            fputs("Self-test failed: TV doubleTap should open Tool Palette\n", stderr)
            return 1
        }

        // 3. Verify Left/Right pure modifier CGEvent flags are distinct
        let leftFlags = CGEventKeySynthesizer.cgEventFlags(for: [.leftControl, .leftShift, .leftCommand])
        let rightFlags = CGEventKeySynthesizer.cgEventFlags(for: [.rightControl, .rightShift, .rightCommand])
        guard leftFlags.rawValue != rightFlags.rawValue else {
            fputs("Self-test failed: Left/Right modifier masks must differ\n", stderr)
            return 1
        }

        // 4. Verify GridPointerEngine 6-level quadtree (3-layer combo preview + 3-layer step)
        var grid = GridPointerEngine(initialRegion: GridRegion(x: 0, y: 0, width: 1600, height: 1000))
        guard grid.currentDisplayStep?.rows == 8, grid.currentDisplayStep?.cols == 8 else {
            fputs("Self-test failed: GridPointerEngine 8x8 combo preview mismatch\n", stderr)
            return 1
        }
        _ = grid.handleKeyDown(.left)
        _ = grid.handleKeyDown(.up)
        _ = grid.handleKeyDown(.down)
        _ = grid.handleKeyDown(.right)
        _ = grid.handleKeyDown(.left)
        guard case .execute(_, .left, nil) = grid.handleKeyDown(.up) else {
            fputs("Self-test failed: GridPointerEngine 6-level leaf execute mismatch\n", stderr)
            return 1
        }

        // 5. Verify VirtualKeyboardEngine 5-page 10×5 layout, unified Action/Control model, Chinese conditional rendering & physical holds
        var vk = VirtualKeyboardEngine()
        guard vk.config.pages.count == 5,
              vk.snapshot.rows == 5, vk.snapshot.cols == 10,
              vk.config.pages[0].cell(row: 0, col: 0)?.kind == .action(.keyChord(KeyChord(key: .digit1)), absorbsModifiers: true),
              vk.config.pages[0].cell(row: 2, col: 9)?.kind == .action(.keyChord(KeyChord(key: .semicolon)), absorbsModifiers: true),
              vk.config.pages[0].cell(row: 4, col: 0)?.kind == .control(.modifier(.leftOption)),
              vk.config.pages[1].cell(row: 1, col: 0)?.kind == .action(.keyChord(KeyChord(key: .grave)), absorbsModifiers: true),
              vk.config.pages[2].cell(row: 3, col: 0)?.label == "()",
              vk.config.pages[2].cell(row: 3, col: 1)?.displayLabel(shiftActive: false, chineseMode: true) == "【】",
              vk.config.pages[3].cell(row: 1, col: 4)?.kind == .action(.keyChord(KeyChord(key: .keypad7)), absorbsModifiers: true),
              vk.config.pages[4].cell(row: 0, col: 0)?.kind == .action(.keyChord(KeyChord(key: .f1)), absorbsModifiers: true),
              vk.config.pages[4].cell(row: 3, col: 4)?.kind == .action(.keyChord(KeyChord(key: .f20)), absorbsModifiers: true),
              vk.config.pages[4].cell(row: 0, col: 6)?.kind == .action(.os(.showDesktop), absorbsModifiers: false) else {
            fputs("Self-test failed: VirtualKeyboardEngine layout mismatch\n", stderr)
            return 1
        }
        // Back hold toggles leftOption latch; Menu hold dispatches unified .os(.switchInputSource)
        _ = vk.handle(.keyEdge(.init(key: .back, kind: .down, timestampNs: 10_000_000)))
        _ = vk.handle(.timerFired(.physicalHold, atNs: 230_000_000))
        _ = vk.handle(.keyEdge(.init(key: .back, kind: .up, timestampNs: 260_000_000)))
        guard vk.modifierStates[.leftOption] == .sticky else {
            fputs("Self-test failed: VirtualKeyboardEngine Back hold leftOption latch mismatch\n", stderr)
            return 1
        }
        _ = vk.handle(.keyEdge(.init(key: .menu, kind: .down, timestampNs: 300_000_000)))
        let menuHold = vk.handle(.timerFired(.physicalHold, atNs: 520_000_000))
        _ = vk.handle(.keyEdge(.init(key: .menu, kind: .up, timestampNs: 560_000_000)))
        guard menuHold.effects == [.performAction(.os(.switchInputSource))] else {
            fputs("Self-test failed: VirtualKeyboardEngine Menu hold IME switch mismatch\n", stderr)
            return 1
        }
        // TV hold cycles dock; TV tap dismisses
        _ = vk.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: 600_000_000)))
        _ = vk.handle(.timerFired(.physicalHold, atNs: 840_000_000))
        _ = vk.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: 890_000_000)))
        guard vk.dockPosition == .top, !vk.isDone else {
            fputs("Self-test failed: VirtualKeyboardEngine TV hold dock cycle mismatch\n", stderr)
            return 1
        }
        _ = vk.handle(.keyEdge(.init(key: .tv, kind: .down, timestampNs: 950_000_000)))
        let vkClose = vk.handle(.keyEdge(.init(key: .tv, kind: .up, timestampNs: 1_010_000_000)))
        guard vkClose.effects.contains(.dismissed), vk.isDone else {
            fputs("Self-test failed: VirtualKeyboardEngine TV tap dismiss mismatch\n", stderr)
            return 1
        }

        // 5b. Verify AppSwitcherEngine native ⌘Tab interactive session flow
        var switcher = AppSwitcherEngine()
        let swOpen = switcher.begin()
        let swNext = switcher.handleKeyEdge(.init(key: .right, kind: .down, timestampNs: 10_000_000))
        let swCommit = switcher.handleKeyEdge(.init(key: .ok, kind: .down, timestampNs: 50_000_000))
        guard swOpen == [.beginSession],
              swNext.first == .step(.next),
              swCommit == [.cancelRepeat, .commit],
              switcher.isDone else {
            fputs("Self-test failed: AppSwitcherEngine flow mismatch\n", stderr)
            return 1
        }

        // 6. Verify all 13 canonical RC003 SVG icon assets and Keymote brand icons load cleanly from bundle
        let missing = RC003IconLibrary.missingIcons()
        guard missing.isEmpty else {
            let names = missing.map(\.rawValue).joined(separator: ", ")
            fputs("Self-test failed: missing RC003 SVG icon assets: \(names)\n", stderr)
            return 1
        }
        let missingBrand = KeymoteBrandIcons.missingBrandAssets()
        guard missingBrand.isEmpty else {
            fputs("Self-test failed: missing Keymote brand icon assets: \(missingBrand.joined(separator: ", "))\n", stderr)
            return 1
        }

        // 7. Verify ATVV 16 kHz capability parsing, IMA-ADPCM decoding & VoiceMicSource resolution
        guard let caps = ATVVCapabilities.parse(Data([0x0B, 0x01, 0x00, 0x00, 0x03, 0x00, 0x78, 0x00, 0x00])),
              caps.supports16kHz, caps.frameSize == 120 else {
            fputs("Self-test failed: ATVV RC003 capability parse mismatch\n", stderr)
            return 1
        }
        var adpcm = IMAADPCMDecoder()
        let pcm = adpcm.decode(Data(repeating: 0x12, count: 120))
        var post = ATVVPCMPostProcessor()
        let floats = post.processToFloat32(pcm, gainPercent: 100)
        guard pcm.count == 240, floats.count == 240 else {
            fputs("Self-test failed: IMA-ADPCM decode/post-process count mismatch\n", stderr)
            return 1
        }
        let vmic = AudioInputDeviceInfo(
            uid: VirtualMicDriverSpec.deviceUID,
            name: VirtualMicDriverSpec.deviceName,
            transport: .usb,
            inputChannelCount: 2,
            outputChannelCount: 2
        )
        let resolvedRemote = VoiceMicSourceResolver.resolve(
            config: VoiceMicConfig(selectedSource: .remoteMic),
            availableInputs: [vmic],
            activeVirtualMic: vmic,
            bleReady: true
        )
        guard resolvedRemote == .remoteMic(virtualDevice: vmic) else {
            fputs("Self-test failed: VoiceMicSourceResolver remote mic resolution mismatch\n", stderr)
            return 1
        }

        // 8. Verify flat JSONC external config DSL export/reload round-trip & JSON Schema generation
        let builtinProfile = KeymoteProfile.builtinDefault()
        do {
            let exportedDSL = try ProfileCodec.exportJSON(profile: builtinProfile)
            let reloaded = ProfileCodec.load(jsonc: exportedDSL)
            guard reloaded.errors.isEmpty, reloaded.profile == builtinProfile else {
                fputs("Self-test failed: ProfileCodec JSONC export/reload round-trip mismatch\n", stderr)
                return 1
            }
            var modifiedProfile = builtinProfile
            modifiedProfile.hud.pillPosition = .top
            let patchDSL = try ProfilePatchEncoder.exportPatchJSON(profile: modifiedProfile)
            let reloadedPatch = ProfileCodec.load(jsonc: patchDSL)
            guard reloadedPatch.errors.isEmpty, reloadedPatch.profile == modifiedProfile else {
                fputs("Self-test failed: ProfilePatchEncoder incremental round-trip mismatch\n", stderr)
                return 1
            }
            let schemaData = Data(ProfileJSONSchema.generateJSON().utf8)
            guard (try JSONSerialization.jsonObject(with: schemaData) as? [String: Any])?["$schema"] != nil else {
                fputs("Self-test failed: ProfileJSONSchema JSON invalid\n", stderr)
                return 1
            }
        } catch {
            fputs("Self-test failed: ProfileCodec error: \(error)\n", stderr)
            return 1
        }

        // 9. Verify packaged localization catalogs (en + zh-Hans) are present and loadable
        let missingL10n = L10n.missingLocalizationResources()
        guard missingL10n.isEmpty else {
            fputs("Self-test failed: Missing localization resources: \(missingL10n.joined(separator: ", "))\n", stderr)
            return 1
        }

        print("Keymote self-test passed.")
        return 0
    }
}

enum KeymoteCLI {
    /// Headless CLI validation for external JSONC configs (ideal for AI Agents & CI checks).
    /// Usage:
    /// - `Keymote --validate-config [path] [--json]`
    /// - `Keymote --print-schema`
    static func runValidateConfig(arguments: [String]) -> Int32 {
        let jsonOutput = arguments.contains("--json")
        var explicitPath: String?
        if let flagIdx = arguments.firstIndex(of: "--validate-config") {
            let nextIdx = flagIdx + 1
            if nextIdx < arguments.count, !arguments[nextIdx].hasPrefix("-") {
                explicitPath = arguments[nextIdx]
            }
        }

        let targetURL: URL
        if let rawPath = explicitPath {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let expanded = rawPath.hasPrefix("~/") ? (home + "/" + rawPath.dropFirst(2)) : rawPath
            targetURL = URL(fileURLWithPath: expanded).standardizedFileURL
        } else {
            targetURL = ConfigStore.defaultConfigURL()
        }

        let fileExists = FileManager.default.fileExists(atPath: targetURL.path)
        if !fileExists {
            if explicitPath != nil {
                let diag = ProfileDiagnostic(severity: .error, path: "", message: L10n.tr("config.error.fileMissing", targetURL.path))
                emitValidationReport(
                    valid: false,
                    url: targetURL,
                    exists: false,
                    profile: nil,
                    errors: [diag],
                    warnings: [],
                    jsonOutput: jsonOutput
                )
                return 1
            } else {
                let builtin = KeymoteProfile.builtinDefault()
                emitValidationReport(
                    valid: true,
                    url: targetURL,
                    exists: false,
                    profile: builtin,
                    errors: [],
                    warnings: [],
                    jsonOutput: jsonOutput
                )
                return 0
            }
        }

        let rawText: String
        do {
            rawText = try String(contentsOf: targetURL, encoding: .utf8)
        } catch {
            let diag = ProfileDiagnostic(severity: .error, path: "", message: L10n.tr("config.error.readFailed", error.localizedDescription))
            emitValidationReport(
                valid: false,
                url: targetURL,
                exists: true,
                profile: nil,
                errors: [diag],
                warnings: [],
                jsonOutput: jsonOutput
            )
            return 1
        }

        let resolved = ProfileCodec.load(jsonc: rawText, allowExternalCommands: true)
        emitValidationReport(
            valid: resolved.isValid,
            url: targetURL,
            exists: true,
            profile: resolved.profile,
            errors: resolved.errors,
            warnings: resolved.warnings,
            jsonOutput: jsonOutput
        )
        return resolved.isValid ? 0 : 1
    }

    private static func emitValidationReport(
        valid: Bool,
        url: URL,
        exists: Bool,
        profile: KeymoteProfile?,
        errors: [ProfileDiagnostic],
        warnings: [ProfileDiagnostic],
        jsonOutput: Bool
    ) {
        if jsonOutput {
            func encodeDiags(_ list: [ProfileDiagnostic]) -> [[String: Any]] {
                list.map { d in
                    var obj: [String: Any] = [
                        "severity": d.severity.rawValue,
                        "path": d.path,
                        "message": d.message,
                        "summary": d.formattedSummary,
                    ]
                    if let line = d.line { obj["line"] = line }
                    if let col = d.column { obj["column"] = col }
                    return obj
                }
            }

            var payload: [String: Any] = [
                "valid": valid,
                "path": url.path,
                "exists": exists,
                "usingBuiltinDefault": !exists && valid,
                "errors": encodeDiags(errors),
                "warnings": encodeDiags(warnings),
            ]
            if let profile {
                let cycleIDs = profile.keymap.cycleLayerIDs
                let onDemandIDs = profile.keymap.allOrderedLayerIDs.filter { !cycleIDs.contains($0) }
                payload["schemaVersion"] = profile.schemaVersion
                payload["layerCount"] = profile.keymap.layers.count
                payload["cycleLayers"] = cycleIDs.map(\.rawValue)
                payload["onDemandLayers"] = onDemandIDs.map(\.rawValue)
                payload["appRuleCount"] = profile.keymap.appRules.count
                payload["virtualKeyboardPages"] = profile.virtualKeyboard.pages.map(\.id)
                payload["gridPointerLevels"] = profile.gridPointer.levels.count
                payload["externalCommandCount"] = profile.externalCommands().count
            }
            if let data = try? JSONSerialization.data(
                withJSONObject: payload,
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            ) {
                print(String(decoding: data, as: UTF8.self))
            }
            return
        }

        if valid {
            if !exists {
                print("OK (using builtin:default; no file at \(url.path))")
            } else if let profile {
                let cycleCount = profile.keymap.cycleLayerIDs.count
                let totalCount = profile.keymap.layers.count
                let vkCount = profile.virtualKeyboard.pages.count
                let gridCount = profile.gridPointer.levels.count
                print("OK: \(url.path) (\(totalCount) layers [\(cycleCount) cycle], \(vkCount) OSK pages, \(gridCount) grid levels, \(warnings.count) warnings)")
            }
        } else {
            fputs("INVALID: \(url.path) (\(errors.count) errors, \(warnings.count) warnings)\n", stderr)
            for err in errors {
                fputs("  ERROR: \(err.formattedSummary)\n", stderr)
            }
        }
        for warn in warnings {
            let stream = valid ? stdout : stderr
            fputs("  WARN: \(warn.formattedSummary)\n", stream)
        }
    }
}

@main
enum KeymoteMain {
    static func main() {
        _ = L10n.loadSavedPreference()
        let args = CommandLine.arguments
        if args.contains("--version") || args.contains("-v") {
            print("keymote \(KeymoteVersion.current)")
            exit(0)
        }
        if args.contains("--help") || args.contains("-h") {
            print("""
            keymote \(KeymoteVersion.current) — macOS host controller for Xiaomi Bluetooth Remote 2 Pro (RC003)

            Usage:
              keymote                               Launch menu bar app
              keymote --version                     Print version
              keymote --validate-config [path] [--json]
                                                    Validate ~/.config/keymote/config.jsonc or a custom path
              keymote --print-schema                Print keymote.schema.json to stdout
              keymote --self-test                   Run headless packaging self-test
            """)
            exit(0)
        }
        if args.contains("--self-test") {
            exit(KeymoteSelfTest.run())
        }
        if args.contains("--print-schema") {
            print(ProfileJSONSchema.generateJSON(), terminator: "")
            exit(0)
        }
        if args.contains("--validate-config") {
            exit(KeymoteCLI.runValidateConfig(arguments: args))
        }
        if args.contains("--render-showcase") {
            MainActor.assumeIsolated {
                let app = NSApplication.shared
                app.setActivationPolicy(.prohibited)
                exit(KeymoteShowcaseCLI.run(arguments: args))
            }
        }
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = KeymoteAppDelegate()
            app.delegate = delegate
            app.run()
        }
    }
}
