import AppKit
import Combine
import Foundation
import KeymoteCore
import KeymoteMac

@MainActor
final class AppViewModel: ObservableObject {
    @Published var snapshot: RuntimeStateSnapshot
    @Published var hudBadgeEnabled: Bool = true
    @Published var pinWhichKeyCard: Bool = false
    @Published var copiedToast: Bool = false

    let runtime: KeymoteRuntime
    private var permissionPollTimer: Timer?

    init(keymap: Keymap = DefaultKeymap.make()) {
        let rt = KeymoteRuntime(keymap: keymap)
        self.runtime = rt
        self.snapshot = RuntimeStateSnapshot(
            device: nil,
            permissions: Permissions.currentSnapshot(),
            shieldActive: false,
            statusMessage: "正在初始化…",
            hud: KeymoteEngine(keymap: keymap).hudSnapshot
        )

        rt.setStateObserver { [weak self] newSnapshot in
            Task { @MainActor [weak self] in
                self?.snapshot = newSnapshot
            }
        }
    }

    func start() {
        runtime.start(enableShield: true)

        // Periodically refresh permission status while either permission is missing
        permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !self.snapshot.permissions.allGranted {
                    self.runtime.refreshPermissions()
                }
            }
        }
    }

    func shutdown() {
        permissionPollTimer?.invalidate()
        permissionPollTimer = nil
        runtime.stop()
    }

    func toggleShield() {
        runtime.setShieldEnabled(!snapshot.shieldActive)
    }

    func selectLayer(_ layerID: LayerID?) {
        runtime.selectLockedLayer(layerID)
    }

    func resetAll() {
        runtime.resetAll()
    }

    func copyKeymapJSON() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(DefaultKeymap.make()),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(json, forType: .string)
        copiedToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            self?.copiedToast = false
        }
    }
}
