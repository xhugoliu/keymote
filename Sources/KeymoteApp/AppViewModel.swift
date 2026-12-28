import AppKit
import Combine
import Foundation
import KeymoteCore
import KeymoteMac

@MainActor
final class AppViewModel: ObservableObject {
    @Published var snapshot: RuntimeStateSnapshot
    @Published var copiedToast: Bool = false
    @Published var copiedDriverInstallToast: Bool = false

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

    func selectLayer(_ layerID: LayerID?) {
        runtime.selectLockedLayer(layerID)
    }

    func resetAll() {
        runtime.resetAll()
    }

    func selectVoiceMicSource(_ source: VoiceMicSource) {
        runtime.selectVoiceMicSource(source)
    }

    func cycleVoiceMicSource() {
        runtime.cycleVoiceMicSource()
    }

    func setVoiceRoutingMode(_ mode: VoiceMicRoutingMode) {
        runtime.setVoiceRoutingMode(mode)
    }

    func setVoiceFallbackToSystem(_ enabled: Bool) {
        runtime.setVoiceFallbackToSystem(enabled)
    }

    func setRemoteMicGainPercent(_ percent: Int) {
        runtime.setRemoteMicGainPercent(percent)
    }

    func requestBluetoothAudio() {
        runtime.requestBluetoothAudio()
    }

    func copyDriverInstallCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("./scripts/install-mic-driver.sh", forType: .string)
        copiedDriverInstallToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            self?.copiedDriverInstallToast = false
        }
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
