import AppKit
import Foundation
import KeymoteCore

/// Extension hook reserved for Phase 2/3 interactive overlays (OSK, tool palette, grid pointer).
public protocol OverlayRouter: AnyObject, Sendable {
    func openOverlay(id: String)
    func closeOverlay(id: String)
    func handleOverlayKeyEdge(overlayID: String, edge: PhysicalKeyEdge)
}

/// Executes non-timer `EngineEffect` outputs against macOS input & workspace APIs.
public final class ActionExecutor: @unchecked Sendable {
    private let synthesizer: CGEventKeySynthesizer
    private let motionDriver: ContinuousMotionDriver
    private let commandQueue = DispatchQueue(label: "keymote.command.runner", qos: .userInitiated)
    public weak var overlayRouter: OverlayRouter?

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

        case .openOverlay(let id):
            overlayRouter?.openOverlay(id: id)

        case .closeOverlay(let id):
            overlayRouter?.closeOverlay(id: id)

        case .forwardToOverlay(let overlayID, let edge):
            overlayRouter?.handleOverlayKeyEdge(overlayID: overlayID, edge: edge)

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

        case .setLayer, .toggleLayer, .cycleLayer, .clearLockedLayer, .pushTransient, .popTransient, .resetAll, .openOverlay:
            break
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
