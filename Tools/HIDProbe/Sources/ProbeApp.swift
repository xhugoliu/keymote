import AppKit
import SwiftUI

@MainActor
final class ProbeAppDelegate: NSObject, NSApplicationDelegate {
    let store = ProbeStore()
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        let rootView = ContentView(store: store)
        let hosting = NSHostingView(rootView: rootView)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1040, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Keymote HID Probe — RC003 并发与鬼影矩阵测试"
        win.contentView = hosting
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = win

        store.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

enum SelfTest {
    static func run() -> Int32 {
        // 1. Verify 7-byte (reportID-prefixed) 2-key Report ID 1 parsing
        let r1 = RC003ReportParser.parse(
            sequence: 1,
            uptimeMs: 100,
            deltaMs: 10,
            reportID: 1,
            bytes: [0x01, 0xF1, 0x00, 0x28, 0x00, 0x00, 0x00],
            sourcePath: "device"
        )
        guard r1.buttons == [.back, .ok], r1.slots == [0x00F1, 0x0028, 0x0000] else {
            fputs("Self-test failed: 7-byte 2-key parse mismatch\n", stderr)
            return 1
        }

        // 2. Verify 6-byte (payload-only) 3-key Report ID 1 parsing
        let r2 = RC003ReportParser.parse(
            sequence: 2,
            uptimeMs: 120,
            deltaMs: 20,
            reportID: 1,
            bytes: [0x52, 0x00, 0x4F, 0x00, 0x80, 0x00],
            sourcePath: "device"
        )
        guard r2.buttons == [.up, .right, .volUp], r2.unknownUsages.isEmpty else {
            fputs("Self-test failed: 6-byte 3-key parse mismatch\n", stderr)
            return 1
        }

        // 3. Verify vendor Report ID 6 is preserved without crashing
        let r3 = RC003ReportParser.parse(
            sequence: 3,
            uptimeMs: 130,
            deltaMs: 10,
            reportID: 6,
            bytes: Array(repeating: 0xAB, count: 120),
            sourcePath: "device"
        )
        guard r3.reportID == 6, r3.rawBytes.count == 120, r3.buttons.isEmpty else {
            fputs("Self-test failed: vendor report parse mismatch\n", stderr)
            return 1
        }

        print("Keymote HID Probe self-test passed.")
        return 0
    }
}

@main
enum ProbeMain {
    static func main() {
        if CommandLine.arguments.contains("--self-test") {
            exit(SelfTest.run())
        }
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = ProbeAppDelegate()
            app.delegate = delegate
            app.run()
        }
    }
}
