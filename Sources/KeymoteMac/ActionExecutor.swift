import AppKit
import Foundation
import KeymoteCore

/// Protocol for built-in interactive tools (Grid Pointer, Virtual Keyboard, Tool Palette, App Switcher)
/// that temporarily take over physical remote keys while active.
public protocol ToolRouter: AnyObject, Sendable {
    func openTool(id: ToolID)
    func closeTool(id: ToolID)
    func handleToolKeyEdge(toolID: ToolID, edge: PhysicalKeyEdge)
    func updateToolConfigs(
        gridPointer: GridPointerConfig,
        virtualKeyboard: VirtualKeyboardConfig,
        toolPalette: ToolPaletteConfig,
        appSwitcher: AppSwitcherConfig
    )
}

public extension ToolRouter {
    func updateToolConfigs(
        gridPointer: GridPointerConfig,
        virtualKeyboard: VirtualKeyboardConfig,
        toolPalette: ToolPaletteConfig,
        appSwitcher: AppSwitcherConfig
    ) {}
}

/// Protocol for routing voice dictation triggers and mic-source switching through `VoiceSessionCoordinator`.
public protocol VoiceActionHandling: AnyObject, Sendable {
    func handleVoiceToggle(chord: KeyChord, tapCount: Int)
    func beginVoicePushToTalk(chord: KeyChord)
    func endVoicePushToTalk(chord: KeyChord)
    func cycleVoiceMicSource()
    func setVoiceMicSource(_ source: VoiceMicSource)
}

public extension VoiceActionHandling {
    func handleVoiceToggle(chord: KeyChord) {
        handleVoiceToggle(chord: chord, tapCount: 1)
    }
}

/// Executes non-timer `EngineEffect` outputs against macOS HID, Workspace, Carbon TIS, and Process APIs.
/// Cleanly separates synthesized input (`InputAction`), direct macOS APIs (`OSAction`), and ordered macros (`MacroAction`).
public final class ActionExecutor: VoiceChordSynthesizing, @unchecked Sendable {
    public let synthesizer: CGEventKeySynthesizer
    private let motionDriver: ContinuousMotionDriver
    private let commandQueue = DispatchQueue(label: "keymote.command.runner", qos: .userInitiated, attributes: .concurrent)
    private let macroQueue = DispatchQueue(label: "keymote.macro.runner", qos: .userInteractive)
    private let securityLock = NSLock()
    private var _allowExternalCommands: Bool = false
    public var onExternalCommandBlocked: (@Sendable (CommandSpec) -> Void)?
    public var onActionFeedback: (@Sendable (String) -> Void)?
    public var commandRunnerOverride: (@Sendable (CommandSpec) -> Void)?
    public weak var toolRouter: ToolRouter?
    public weak var voiceHandler: VoiceActionHandling?

    public var allowExternalCommands: Bool {
        get {
            securityLock.lock()
            defer { securityLock.unlock() }
            return _allowExternalCommands
        }
        set {
            securityLock.lock()
            _allowExternalCommands = newValue
            securityLock.unlock()
        }
    }

    public init(
        synthesizer: CGEventKeySynthesizer = CGEventKeySynthesizer(),
        motionDriver: ContinuousMotionDriver = ContinuousMotionDriver()
    ) {
        self.synthesizer = synthesizer
        self.motionDriver = motionDriver
    }

    public func execute(_ effect: EngineEffect) {
        switch effect {
        case .performAction(let action):
            performAction(action)

        case .beginContinuous(let continuous):
            switch continuous {
            case .holdChord(let chord):
                synthesizer.beginHoldChord(chord)
            case .voicePushToTalk(let chord):
                if let voiceHandler {
                    voiceHandler.beginVoicePushToTalk(chord: chord)
                } else {
                    synthesizer.beginHoldChord(chord)
                }
            case .movePointer(let dir, let profile):
                motionDriver.startPointer(direction: dir, profile: profile)
            case .smoothScroll(let dir, let profile):
                motionDriver.startScroll(direction: dir, profile: profile)
            case .peekOverview:
                break
            }

        case .endContinuous(let continuous):
            switch continuous {
            case .holdChord(let chord):
                synthesizer.endHoldChord(chord)
            case .voicePushToTalk(let chord):
                if let voiceHandler {
                    voiceHandler.endVoicePushToTalk(chord: chord)
                } else {
                    synthesizer.endHoldChord(chord)
                }
            case .movePointer, .smoothScroll:
                motionDriver.stop()
            case .peekOverview:
                break
            }

        case .openTool(let id):
            toolRouter?.openTool(id: id)

        case .closeTool(let id):
            toolRouter?.closeTool(id: id)

        case .forwardToTool(let toolID, let edge):
            toolRouter?.handleToolKeyEdge(toolID: toolID, edge: edge)

        case .scheduleTimer, .cancelTimer, .openSettings:
            break
        }
    }

    public func emergencyReleaseAll() {
        motionDriver.stop()
        synthesizer.releaseAllHeld()
    }

    /// Dispatches any host-executable `Action` by category (`InputAction`, `OSAction`, `MacroAction`).
    /// `EngineAction` is resolved internally by `KeymoteEngine` / `KeymoteRuntime`.
    public func performAction(_ action: Action, emitFeedback: Bool = true) {
        switch action {
        case .input(let inputAction):
            performInputAction(inputAction, emitFeedback: emitFeedback)

        case .os(let osAction):
            performOSAction(osAction, emitFeedback: emitFeedback)

        case .macro(let macro):
            performMacroAction(macro, emitFeedback: emitFeedback)

        case .engine:
            break
        }
    }

    /// Returns the transient bottom-pill label for discrete actions that lack native macOS OSD/animation
    /// (`playPause`/`nextTrack`/`previousTrack`, `macro`, and authorized `runCommand`;
    /// `switchInputSource` dynamically appends the switched input source name at execution time).
    public static func discreteFeedbackLabel(for action: Action) -> String? {
        switch action {
        case .input(.mediaKey(let mediaKey)):
            switch mediaKey {
            case .playPause, .nextTrack, .previousTrack:
                return mediaKey.displayLabel
            case .volumeUp, .volumeDown, .mute, .brightnessUp, .brightnessDown:
                return nil
            }
        case .macro(let macro):
            return macro.steps.isEmpty ? nil : macro.defaultHUDLabel
        case .os(.runCommand(let spec)):
            let label = spec.label ?? URL(fileURLWithPath: spec.executable).lastPathComponent
            return label.isEmpty ? nil : label
        case .input, .os, .engine:
            return nil
        }
    }

    // MARK: - 1. Pure HID Input Synthesis (`InputAction`)

    private func performInputAction(_ action: InputAction, emitFeedback: Bool) {
        switch action {
        case .keyChord(let chord):
            synthesizer.tapChord(chord)

        case .mouseClick(let button):
            synthesizer.clickMouse(button)

        case .scrollStep(let direction, let pixels):
            synthesizer.scrollStep(direction: direction, pixels: pixels)

        case .mediaKey(let mediaKey):
            synthesizer.sendMediaKey(mediaKey)
            if emitFeedback, let label = Self.discreteFeedbackLabel(for: .input(.mediaKey(mediaKey))) {
                onActionFeedback?(label)
            }
        }
    }

    // MARK: - 2. Native macOS OS / Workspace / Carbon TIS APIs (`OSAction`)

    private func performOSAction(_ action: OSAction, emitFeedback: Bool) {
        switch action {
        case .missionControl:
            // Launch via LaunchServices (`NSWorkspace`) so macOS 27 AMFI Launch Constraints are satisfied.
            openMissionControlDocklet(arguments: [])

        case .showDesktop:
            openMissionControlDocklet(arguments: ["1"])

        case .appExpose:
            openMissionControlDocklet(arguments: ["2"])

        case .launchpad:
            let candidates = ["/System/Applications/Apps.app", "/System/Applications/Launchpad.app"]
            if let path = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) {
                let url = URL(fileURLWithPath: path)
                DispatchQueue.main.async {
                    let config = NSWorkspace.OpenConfiguration()
                    config.addsToRecentItems = false
                    NSWorkspace.shared.openApplication(at: url, configuration: config)
                }
            }

        case .screenshotToolbar:
            let url = URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app")
            DispatchQueue.main.async {
                let config = NSWorkspace.OpenConfiguration()
                config.addsToRecentItems = false
                NSWorkspace.shared.openApplication(at: url, configuration: config)
            }

        case .switchInputSource:
            if Thread.isMainThread {
                let badge = MainActor.assumeIsolated {
                    InputSourceManager.switchToNextInputSource()
                }
                if emitFeedback {
                    onActionFeedback?(L10n.tr("action.notice.ime", badge.shortLabel))
                }
            } else {
                DispatchQueue.main.async { [weak self] in
                    let badge = InputSourceManager.switchToNextInputSource()
                    if emitFeedback {
                        self?.onActionFeedback?(L10n.tr("action.notice.ime", badge.shortLabel))
                    }
                }
            }

        case .voiceToggle(let chord, let tapCount):
            if let voiceHandler {
                voiceHandler.handleVoiceToggle(chord: chord, tapCount: tapCount)
            } else {
                synthesizer.tapChord(chord, count: tapCount)
            }

        case .cycleVoiceMicSource:
            voiceHandler?.cycleVoiceMicSource()

        case .setVoiceMicSource(let source):
            voiceHandler?.setVoiceMicSource(source)

        case .activateApp(let bundleID):
            DispatchQueue.main.async {
                if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
                    running.activate(options: [.activateAllWindows])
                } else if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                    NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
                }
            }

        case .runCommand(let spec):
            runCommandAsync(spec, emitFeedback: emitFeedback)
        }
    }

    // MARK: - 3. Ordered Multi-Step Macros (`MacroAction`)

    private func performMacroAction(_ macro: MacroAction, emitFeedback: Bool) {
        guard !macro.steps.isEmpty else { return }
        if emitFeedback, let label = Self.discreteFeedbackLabel(for: .macro(macro)) {
            onActionFeedback?(label)
        }
        macroQueue.async { [weak self] in
            guard let self else { return }
            let defaultDelayUs = useconds_t(max(0, macro.defaultDelayMs) * 1000)
            var previousWasExecutable = false

            for step in macro.steps {
                switch step {
                case .delay(let ms):
                    let us = useconds_t(max(0, ms) * 1000)
                    if us > 0 { usleep(us) }
                    previousWasExecutable = false

                case .input(let inputAction):
                    if previousWasExecutable && defaultDelayUs > 0 {
                        usleep(defaultDelayUs)
                    }
                    self.performInputAction(inputAction, emitFeedback: false)
                    self.synthesizer.flush()
                    previousWasExecutable = true

                case .os(let osAction):
                    if previousWasExecutable && defaultDelayUs > 0 {
                        usleep(defaultDelayUs)
                    }
                    self.performOSAction(osAction, emitFeedback: false)
                    previousWasExecutable = true
                }
            }
        }
    }

    private func openMissionControlDocklet(arguments: [String]) {
        let url = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        DispatchQueue.main.async {
            let config = NSWorkspace.OpenConfiguration()
            config.arguments = arguments
            config.createsNewApplicationInstance = true
            config.activates = false
            config.addsToRecentItems = false
            NSWorkspace.shared.openApplication(at: url, configuration: config)
        }
    }

    // MARK: - VoiceChordSynthesizing

    public func tapVoiceChord(_ chord: KeyChord, tapCount: Int) {
        synthesizer.tapChord(chord, count: tapCount)
    }

    public func beginVoiceHoldChord(_ chord: KeyChord) {
        synthesizer.beginHoldChord(chord)
    }

    public func endVoiceHoldChord(_ chord: KeyChord) {
        synthesizer.endHoldChord(chord)
    }

    private func runCommandAsync(_ spec: CommandSpec, emitFeedback: Bool) {
        guard allowExternalCommands else {
            onExternalCommandBlocked?(spec)
            return
        }
        if emitFeedback, let label = Self.discreteFeedbackLabel(for: .os(.runCommand(spec))) {
            onActionFeedback?(label)
        }
        if let override = commandRunnerOverride {
            commandQueue.async {
                override(spec)
            }
            return
        }
        commandQueue.async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: spec.executable)
            proc.arguments = spec.arguments
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            // Reap child asynchronously without blocking `commandQueue` for slow/long-running commands.
            proc.terminationHandler = { _ in }
            try? proc.run()
        }
    }
}
