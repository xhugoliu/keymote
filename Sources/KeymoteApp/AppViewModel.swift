import AppKit
import Combine
import Foundation
import KeymoteCore
import KeymoteMac

@MainActor
final class AppViewModel: ObservableObject {
    @Published var snapshot: RuntimeStateSnapshot
    @Published var appLanguage: AppLanguage
    @Published var resolvedLanguage: ResolvedLanguage
    @Published var copiedToast: Bool = false
    @Published var copiedBundleIDToast: Bool = false
    @Published var copiedDriverInstallToast: Bool = false
    @Published var updatePhase: AppUpdatePhase = .idle
    @Published var autoCheckForUpdates: Bool

    let runtime: KeymoteRuntime
    let updater: AppUpdater
    var onLanguageChanged: (() -> Void)?
    private var permissionPollTimer: Timer?

    init(configStore: ConfigStore = ConfigStore(), updater: AppUpdater = AppUpdater()) {
        let initialPref = L10n.loadSavedPreference()
        self.appLanguage = initialPref
        self.resolvedLanguage = L10n.resolvedLanguage
        self.updater = updater
        self.autoCheckForUpdates = updater.autoCheckEnabled

        let rt = KeymoteRuntime(configStore: configStore)
        self.runtime = rt
        let initialProfile = rt.currentProfile
        let initialConfig = rt.currentConfigSnapshot
        self.snapshot = RuntimeStateSnapshot(
            device: nil,
            permissions: Permissions.currentSnapshot(),
            shieldActive: false,
            statusMessage: L10n.tr("runtime.initializing"),
            statusIsAlert: false,
            hud: KeymoteEngine(profile: initialProfile).hudSnapshot,
            hudConfig: initialProfile.hud,
            voice: VoiceSessionSnapshot(),
            config: initialConfig,
            frontmostBundleID: nil
        )

        rt.setStateObserver { [weak self] newSnapshot in
            Task { @MainActor [weak self] in
                self?.snapshot = newSnapshot
            }
        }

        updater.setPhaseObserver { [weak self] phase in
            Task { @MainActor [weak self] in
                self?.updatePhase = phase
            }
        }
    }

    /// Isolated initializer used solely by headless `--render-showcase` so offscreen rendering never
    /// starts HID/BT/CoreAudio or touches the user's real `~/.config/keymote` or `UserDefaults`.
    init(
        showcaseSnapshot: RuntimeStateSnapshot,
        profile: KeymoteProfile,
        language: ResolvedLanguage
    ) {
        self.appLanguage = language == .zhHans ? .zhHans : .en
        self.resolvedLanguage = language
        let dummySuite = UserDefaults(suiteName: "com.xhugoliu.keymote.showcase.\(UUID().uuidString)") ?? .standard
        self.updater = AppUpdater(defaults: dummySuite)
        self.autoCheckForUpdates = true
        let dummyURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("keymote-showcase-\(UUID().uuidString)/config.jsonc")
        let dummyStore = ConfigStore(configFileURL: dummyURL)
        self.runtime = KeymoteRuntime(configStore: dummyStore)
        self.snapshot = showcaseSnapshot
    }

    func setAppLanguage(_ language: AppLanguage) {
        let resolved = L10n.saveAndApplyPreference(language)
        appLanguage = language
        resolvedLanguage = resolved
        runtime.refreshLocalization()
        onLanguageChanged?()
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

    func selectLayer(_ layerID: LayerID) {
        runtime.selectLayer(layerID)
    }

    func resetAll() {
        runtime.resetAll()
    }

    // MARK: - Declarative Configuration & External Command Controls

    func openConfigFile() {
        do {
            let url = try runtime.ensureStarterConfigFile()
            NSWorkspace.shared.open(url)
        } catch {
            NSSound.beep()
        }
    }

    func revealConfigInFinder() {
        let targetURL: URL
        if FileManager.default.fileExists(atPath: snapshot.config.configFileURL.path) {
            targetURL = snapshot.config.configFileURL
        } else if let created = try? runtime.ensureStarterConfigFile() {
            targetURL = created
        } else {
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([targetURL])
    }

    func reloadConfigFromDisk() {
        runtime.reloadConfigFromDisk()
    }

    func setAllowExternalCommands(_ allowed: Bool) {
        runtime.setAllowExternalCommands(allowed)
    }

    func copyEffectiveConfigJSON() {
        guard let json = runtime.exportEffectiveProfileJSON() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(json, forType: .string)
        copiedToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            self?.copiedToast = false
        }
    }

    func copyFrontmostBundleID() {
        guard let bundleID = snapshot.frontmostBundleID, !bundleID.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(bundleID, forType: .string)
        copiedBundleIDToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            self?.copiedBundleIDToast = false
        }
    }

    // MARK: - Voice Microphone Source Controls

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
        let command: String
        if let bundledScript = Bundle.main.resourceURL?
            .appendingPathComponent("Drivers/install-mic-driver.sh"),
           FileManager.default.isExecutableFile(atPath: bundledScript.path) {
            let path = bundledScript.path
            command = path.contains(" ") ? "\"\(path)\"" : path
        } else {
            command = "./scripts/install-mic-driver.sh"
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        copiedDriverInstallToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            self?.copiedDriverInstallToast = false
        }
    }

    // MARK: - In-App Software Updates

    func setAutoCheckForUpdates(_ enabled: Bool) {
        autoCheckForUpdates = enabled
        updater.setAutoCheckEnabled(enabled)
    }

    func scheduleStartupUpdateCheckIfEnabled() {
        updater.scheduleStartupAutoCheckIfNeeded()
    }

    func checkForUpdates() {
        updater.checkForUpdates(silentOnFailure: false)
    }

    func downloadAndInstallUpdate() {
        guard let update = updatePhase.availableUpdate else { return }
        updater.downloadAndInstall(update) {
            Task { @MainActor in
                NSApp.terminate(nil)
            }
        }
    }

    func openUpdateReleasePage() {
        let targetURL = updatePhase.availableUpdate?.releasePageURL
            ?? UpdateManifestEvaluator.defaultReleasesPageURL
        NSWorkspace.shared.open(targetURL)
    }
}
