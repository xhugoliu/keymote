import AppKit
import Darwin
import Foundation
import KeymoteCore
import KeymoteMac

@MainActor
final class KeymoteAppDelegate: NSObject, NSApplicationDelegate {
    private let viewModel = AppViewModel()
    private var statusBarController: StatusBarController?
    private var hudController: HUDWindowController?
    private var gridPointerController: GridPointerController?
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusBarController = StatusBarController(viewModel: viewModel)
        hudController = HUDWindowController(viewModel: viewModel)
        let gridTool = GridPointerController(runtime: viewModel.runtime)
        gridPointerController = gridTool
        viewModel.runtime.setToolRouter(gridTool)
        installSignalHandlers()

        viewModel.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        viewModel.shutdown()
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

        // 2. Core engine smoke test (OK tap left-click / hold Grid Pointer, D-pad continuous pointer)
        var engine = KeymoteEngine(keymap: keymap)
        let okDown = engine.handle(.keyEdge(.init(key: .ok, kind: .down, timestampNs: 10_000_000)))
        guard okDown.effects == [.scheduleTimer(.hold, fireAtNs: 250_000_000)] else {
            fputs("Self-test failed: OK down schedule mismatch\n", stderr)
            return 1
        }
        let okUp = engine.handle(.keyEdge(.init(key: .ok, kind: .up, timestampNs: 60_000_000)))
        guard okUp.effects == [.cancelTimer(.hold), .performAction(.mouseClick(.left))] else {
            fputs("Self-test failed: OK tap mismatch\n", stderr)
            return 1
        }

        let upDown = engine.handle(.keyEdge(.init(key: .up, kind: .down, timestampNs: 100_000_000)))
        guard upDown.effects == [.scheduleTimer(.hold, fireAtNs: 280_000_000)] else {
            fputs("Self-test failed: Up down schedule mismatch\n", stderr)
            return 1
        }
        let upHold = engine.handle(.timerFired(.hold, atNs: 280_000_000))
        guard upHold.effects == [.beginContinuous(.movePointer(.up))] else {
            fputs("Self-test failed: Up pointer start mismatch\n", stderr)
            return 1
        }
        let upEnd = engine.handle(.keyEdge(.init(key: .up, kind: .up, timestampNs: 400_000_000)))
        guard upEnd.effects == [.endContinuous(.movePointer(.up))] else {
            fputs("Self-test failed: Up pointer end mismatch\n", stderr)
            return 1
        }

        // 3. Verify Left/Right pure modifier CGEvent flags are distinct
        let leftFlags = CGEventKeySynthesizer.cgEventFlags(for: DefaultKeymap.weTypeToggleVoiceChord.modifiers)
        let rightFlags = CGEventKeySynthesizer.cgEventFlags(for: DefaultKeymap.weTypePushToTalkChord.modifiers)
        guard leftFlags.rawValue != rightFlags.rawValue else {
            fputs("Self-test failed: Left/Right WeType modifier masks must differ\n", stderr)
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

        print("Keymote self-test passed.")
        return 0
    }
}

@main
enum KeymoteMain {
    static func main() {
        if CommandLine.arguments.contains("--self-test") {
            exit(KeymoteSelfTest.run())
        }
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = KeymoteAppDelegate()
            app.delegate = delegate
            app.run()
        }
    }
}
