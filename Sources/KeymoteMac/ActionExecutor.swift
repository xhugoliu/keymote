import AppKit
import Foundation
import KeymoteCore

/// Protocol for built-in interactive tools (Grid Pointer, future OSK / Tool Palette)
/// that temporarily take over physical remote keys while active.
public protocol ToolRouter: AnyObject, Sendable {
    func openTool(id: ToolID)
    func closeTool(id: ToolID)
    func handleToolKeyEdge(toolID: ToolID, edge: PhysicalKeyEdge)
}

/// Executes non-timer `EngineEffect` outputs against macOS input & workspace APIs.
public final class ActionExecutor: @unchecked Sendable {
    public let synthesizer: CGEventKeySynthesizer
    private let motionDriver: ContinuousMotionDriver
    private let commandQueue = DispatchQueue(label: "keymote.command.runner", qos: .userInitiated)
    public weak var toolRouter: ToolRouter?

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
            performDiscreteAction(action)

        case .beginContinuous(let continuous):
            switch continuous {
            case .holdChord(let chord):
                synthesizer.beginHoldChord(chord)
            case .movePointer(let dir, let profile):
                motionDriver.startPointer(direction: dir, profile: profile)
            case .smoothScroll(let dir, let profile):
                motionDriver.startScroll(direction: dir, profile: profile)
            case .peekWhichKeyCard:
                break
            }

        case .endContinuous(let continuous):
            switch continuous {
            case .holdChord(let chord):
                synthesizer.endHoldChord(chord)
            case .movePointer, .smoothScroll:
                motionDriver.stop()
            case .peekWhichKeyCard:
                break
            }

        case .openTool(let id):
            toolRouter?.openTool(id: id)

        case .closeTool(let id):
            toolRouter?.closeTool(id: id)

        case .forwardToTool(let toolID, let edge):
            toolRouter?.handleToolKeyEdge(toolID: toolID, edge: edge)

        case .scheduleTimer, .cancelTimer:
            break
        }
    }

    public func emergencyReleaseAll() {
        motionDriver.stop()
        synthesizer.releaseAllHeld()
    }

    private func performDiscreteAction(_ action: Action) {
        switch action {
        case .keyChord(let chord):
            synthesizer.tapChord(chord)

        case .mouseClick(let button):
            synthesizer.clickMouse(button)

        case .scrollStep(let direction, let pixels):
            synthesizer.scrollStep(direction: direction, pixels: pixels)

        case .systemMedia(let mediaKey):
            synthesizer.sendMediaKey(mediaKey)

        case .systemAction(let sysAction):
            performSystemAction(sysAction)

        case .runCommand(let spec):
            runCommandAsync(spec)

        case .activateApp(let bundleID):
            DispatchQueue.main.async {
                if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
                    running.activate(options: [.activateAllWindows])
                } else if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                    NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
                }
            }

        case .setLayer, .toggleLayer, .cycleLayer, .clearLockedLayer, .pushTransient, .popTransient, .toggleWhichKeyCard, .resetAll, .openTool:
            break
        }
    }

    private func performSystemAction(_ action: SystemAction) {
        switch action {
        case .missionControl:
            let url = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
            DispatchQueue.main.async {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
        case .showDesktop:
            synthesizer.tapChord(KeyChord(modifiers: [.fn], key: .f11))
        case .appExpose:
            synthesizer.tapChord(KeyChord(modifiers: [.leftControl], key: .downArrow))
        }
    }

    private func runCommandAsync(_ spec: CommandSpec) {
        commandQueue.async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: spec.executable)
            proc.arguments = spec.arguments
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()
        }
    }
}
