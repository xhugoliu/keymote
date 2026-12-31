import AppKit
import Foundation
import KeymoteCore

public struct RuntimeStateSnapshot: Equatable, Sendable {
    public let device: RC003DeviceInfo?
    public let permissions: PermissionSnapshot
    public let shieldActive: Bool
    public let statusMessage: String
    public let statusIsAlert: Bool
    public let hud: HUDSnapshot
    public let hudConfig: HUDConfig
    public let voice: VoiceSessionSnapshot
    public let config: ConfigStateSnapshot
    public let frontmostBundleID: String?
    public let actionNotice: String?
    public let actionNoticeSequence: UInt64
    public let overlayIdleCountdownSeconds: Int?
    public let overlayIdleCountdownSequence: UInt64

    public init(
        device: RC003DeviceInfo?,
        permissions: PermissionSnapshot,
        shieldActive: Bool,
        statusMessage: String,
        statusIsAlert: Bool = false,
        hud: HUDSnapshot,
        hudConfig: HUDConfig = .default,
        voice: VoiceSessionSnapshot = VoiceSessionSnapshot(),
        config: ConfigStateSnapshot = ConfigStateSnapshot(),
        frontmostBundleID: String? = nil,
        actionNotice: String? = nil,
        actionNoticeSequence: UInt64 = 0,
        overlayIdleCountdownSeconds: Int? = nil,
        overlayIdleCountdownSequence: UInt64 = 0
    ) {
        self.device = device
        self.permissions = permissions
        self.shieldActive = shieldActive
        self.statusMessage = statusMessage
        self.statusIsAlert = statusIsAlert
        self.hud = hud
        self.hudConfig = hudConfig
        self.voice = voice
        self.config = config
        self.frontmostBundleID = frontmostBundleID
        self.actionNotice = actionNotice
        self.actionNoticeSequence = actionNoticeSequence
        self.overlayIdleCountdownSeconds = overlayIdleCountdownSeconds
        self.overlayIdleCountdownSequence = overlayIdleCountdownSequence
    }
}

/// Coordinates `KeyEventSource`, `NativeKeyShield`, `FrontmostAppMonitor`,
/// `VoiceSessionCoordinator`, `ConfigStore`, monotonic timers, `KeymoteEngine`, and `ActionExecutor`.
public final class KeymoteRuntime: @unchecked Sendable {
    private let engineQueue = DispatchQueue(label: "keymote.runtime.engine", qos: .userInteractive)
    private let keySource: KeyEventSource
    private let shield: NativeKeyShield
    private let executor: ActionExecutor
    private let voiceCoordinator: VoiceSessionCoordinator
    private let configStore: ConfigStore?
    private var activeProfile: KeymoteProfile
    private var engine: KeymoteEngine
    private var timers: [TimerKind: DispatchSourceTimer] = [:]

    private let lifecycleLock = NSLock()
    private var isRunning = false
    private var frontmostMonitor: FrontmostAppMonitor?
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var sessionActiveObserver: NSObjectProtocol?

    private var deviceInfo: RC003DeviceInfo?
    private var voiceSnapshot: VoiceSessionSnapshot
    private var configSnapshot: ConfigStateSnapshot
    private var lastExternalFrontmostBundleID: String?
    private var lastActionNotice: String?
    private var actionNoticeSequence: UInt64 = 0
    private var overlayIdleWarningTimer: DispatchSourceTimer?
    private var pendingOverlayIdleWarnings: [OverlayIdleCountdown.Checkpoint] = []
    private var overlayIdleCountdownSeconds: Int?
    private var overlayIdleCountdownSequence: UInt64 = 0
    private enum RuntimeStatusState {
        case initializing
        case hid(KeySourceStatus)
        case shieldRestored
        case alert(String)
        case customRoutine(String)

        var localizedMessage: String {
            switch self {
            case .initializing:
                return L10n.tr("runtime.initializing")
            case .hid(let status):
                return status.localizedMessage
            case .shieldRestored:
                return L10n.tr("runtime.shieldRestored")
            case .alert(let msg), .customRoutine(let msg):
                return msg
            }
        }

        var isAlert: Bool {
            switch self {
            case .initializing, .shieldRestored, .customRoutine:
                return false
            case .hid(let status):
                return status.isAlert
            case .alert:
                return true
            }
        }
    }

    private var lastShieldVerifyNs: UInt64 = 0
    private var statusState: RuntimeStatusState = .initializing
    private var onStateChanged: (@Sendable (RuntimeStateSnapshot) -> Void)?
    private var onOpenSettingsRequested: (@Sendable (OverviewTarget) -> Void)?
    private var keyCaptureHandler: (@Sendable (PhysicalKeyEdge) -> Bool)?

    private static let shieldVerifyIntervalNs: UInt64 = 30_000_000_000

    public init(
        keymap: Keymap = DefaultKeymap.make(),
        keySource: KeyEventSource = RC003HIDSource(),
        shield: NativeKeyShield = NativeKeyShield(),
        executor: ActionExecutor = ActionExecutor(),
        voiceCoordinator: VoiceSessionCoordinator = VoiceSessionCoordinator()
    ) {
        let initialProfile = KeymoteProfile(keymap: keymap)
        self.configStore = nil
        self.activeProfile = initialProfile
        self.engine = KeymoteEngine(profile: initialProfile)
        self.keySource = keySource
        self.shield = shield
        self.executor = executor
        self.voiceCoordinator = voiceCoordinator
        self.voiceSnapshot = voiceCoordinator.currentSnapshot
        self.configSnapshot = ConfigStateSnapshot(
            externalCommands: initialProfile.externalCommands(),
            allowExternalCommands: executor.allowExternalCommands
        )
        self.voiceCoordinator.setChordSynthesizer(executor)
        self.executor.voiceHandler = voiceCoordinator
    }

    public init(
        configStore: ConfigStore,
        keySource: KeyEventSource = RC003HIDSource(),
        shield: NativeKeyShield = NativeKeyShield(),
        executor: ActionExecutor = ActionExecutor(),
        voiceCoordinator: VoiceSessionCoordinator = VoiceSessionCoordinator()
    ) {
        let initialProfile = configStore.loadInitial()
        let initialConfigSnap = configStore.currentSnapshot
        self.configStore = configStore
        self.activeProfile = initialProfile
        self.engine = KeymoteEngine(profile: initialProfile)
        self.keySource = keySource
        self.shield = shield
        self.executor = executor
        self.voiceCoordinator = voiceCoordinator
        self.voiceSnapshot = voiceCoordinator.currentSnapshot
        self.configSnapshot = initialConfigSnap
        self.executor.allowExternalCommands = initialConfigSnap.allowExternalCommands
        self.voiceCoordinator.applyTimingConfig(initialProfile.voiceTiming)
        self.voiceCoordinator.setChordSynthesizer(executor)
        self.executor.voiceHandler = voiceCoordinator
    }

    public func setStateObserver(_ observer: @escaping @Sendable (RuntimeStateSnapshot) -> Void) {
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.onStateChanged = observer
            self.emitSnapshotLocked()
        }
    }

    public func setOpenSettingsHandler(_ handler: (@Sendable (OverviewTarget) -> Void)?) {
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.onOpenSettingsRequested = handler
        }
    }

    public func start(enableShield: Bool = true) {
        lifecycleLock.lock()
        isRunning = true
        lifecycleLock.unlock()

        shield.onStatusChanged = { [weak self] active, detail in
            guard let self else { return }
            self.engineQueue.async {
                if let detail {
                    self.statusState = active ? .customRoutine(detail) : .alert(detail)
                } else if active, case .alert(let msg) = self.statusState, msg.hasPrefix("hidutil ") {
                    self.statusState = .shieldRestored
                }
                self.emitSnapshotLocked()
            }
        }

        keySource.onKeyEdges = { [weak self] edges in
            guard let self else { return }
            self.engineQueue.async {
                if self.deviceInfo != nil, edges.contains(where: { $0.kind == .down }) {
                    let nowNs = MonotonicClock.nowNanoseconds()
                    if nowNs >= self.lastShieldVerifyNs,
                       nowNs - self.lastShieldVerifyNs >= Self.shieldVerifyIntervalNs {
                        self.lastShieldVerifyNs = nowNs
                        self.shield.verifyAndRepairIfNeeded()
                    }
                }
                for edge in edges {
                    if let capture = self.keyCaptureHandler, capture(edge) {
                        continue
                    }
                    self.processLocked(.keyEdge(edge))
                }
            }
        }

        keySource.onConnectionChanged = { [weak self] info in
            guard let self else { return }
            self.engineQueue.async {
                self.deviceInfo = info
                if info == nil {
                    self.shield.handleDeviceDisconnected()
                    self.processLocked(.deviceDisconnected(atNs: MonotonicClock.nowNanoseconds()))
                    self.voiceCoordinator.emergencyCleanup()
                    self.executor.emergencyReleaseAll()
                } else {
                    self.lastShieldVerifyNs = MonotonicClock.nowNanoseconds()
                    self.shield.handleDeviceConnected()
                    self.voiceCoordinator.handleRemoteOrSystemWake()
                    self.emitSnapshotLocked()
                }
            }
        }

        keySource.onStatusChanged = { [weak self] status in
            guard let self else { return }
            self.engineQueue.async {
                self.statusState = .hid(status)
                self.emitSnapshotLocked()
            }
        }

        if enableShield {
            let res = shield.enable()
            engineQueue.async { [weak self] in
                guard let self else { return }
                self.lastShieldVerifyNs = MonotonicClock.nowNanoseconds()
                if !res.ok {
                    self.statusState = .alert(res.detail)
                }
                self.emitSnapshotLocked()
            }
        }

        executor.onActionFeedback = { [weak self] label in
            guard let self, !label.isEmpty else { return }
            self.engineQueue.async {
                // Interactive tools render their own inline feedback; suppress stray pill banners while a tool owns the screen.
                guard self.engine.activeToolID == nil else { return }
                self.lastActionNotice = label
                self.actionNoticeSequence &+= 1
                self.emitSnapshotLocked()
            }
        }

        executor.onExternalCommandBlocked = { [weak self] spec in
            guard let self else { return }
            if let store = self.configStore {
                store.postExternalCommandBlockedNotice(spec)
            } else {
                self.engineQueue.async {
                    let name = spec.label ?? URL(fileURLWithPath: spec.executable).lastPathComponent
                    self.configSnapshot = ConfigStateSnapshot(
                        configFileURL: self.configSnapshot.configFileURL,
                        schemaFileURL: self.configSnapshot.schemaFileURL,
                        isCustomFilePresent: self.configSnapshot.isCustomFilePresent,
                        isUsingBuiltinDefault: self.configSnapshot.isUsingBuiltinDefault,
                        hasLoadErrors: self.configSnapshot.hasLoadErrors,
                        errors: self.configSnapshot.errors,
                        warnings: self.configSnapshot.warnings,
                        externalCommands: self.configSnapshot.externalCommands,
                        allowExternalCommands: self.configSnapshot.allowExternalCommands,
                        lastReloadedAt: self.configSnapshot.lastReloadedAt,
                        lastNotice: L10n.tr("runtime.commandBlocked", name),
                        lastNoticeIsWarning: true,
                        noticeSequence: self.configSnapshot.noticeSequence &+ 1
                    )
                    self.emitSnapshotLocked()
                }
            }
        }

        if let configStore {
            configStore.onProfileChanged = { [weak self] newProfile, newConfigSnap in
                guard let self else { return }
                self.engineQueue.async {
                    self.applyProfileLocked(newProfile, configSnapshot: newConfigSnap)
                }
            }
            configStore.onStateChanged = { [weak self] newConfigSnap in
                guard let self else { return }
                self.engineQueue.async {
                    self.configSnapshot = newConfigSnap
                    self.executor.allowExternalCommands = newConfigSnap.allowExternalCommands
                    self.emitSnapshotLocked()
                }
            }
            configStore.startWatching()
        }

        voiceCoordinator.setStateObserver { [weak self] newVoice in
            guard let self else { return }
            self.engineQueue.async {
                self.voiceSnapshot = newVoice
                self.emitSnapshotLocked()
            }
        }
        voiceCoordinator.start()
        keySource.start()

        let registerMainObservers: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            self.lifecycleLock.lock()
            let stillRunning = self.isRunning
            self.lifecycleLock.unlock()
            guard stillRunning else { return }

            self.teardownMainObserversOnMain()

            let ownBundleID = Bundle.main.bundleIdentifier ?? "com.xhugoliu.keymote"
            let monitor = FrontmostAppMonitor { [weak self] bundleID in
                guard let self else { return }
                self.engineQueue.async {
                    // Ignore Keymote's own menu bar popover activation so active App-Aware layers and Bundle ID copy stay intact.
                    if let bundleID, bundleID == ownBundleID {
                        return
                    }
                    if let bundleID, !bundleID.isEmpty {
                        self.lastExternalFrontmostBundleID = bundleID
                    }
                    self.processLocked(.frontmostAppChanged(bundleID: bundleID, atNs: MonotonicClock.nowNanoseconds()))
                }
            }
            monitor.start()
            self.frontmostMonitor = monitor

            let center = NSWorkspace.shared.notificationCenter
            self.sleepObserver = center.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.engineQueue.async {
                    self.processLocked(.deviceDisconnected(atNs: MonotonicClock.nowNanoseconds()))
                    self.voiceCoordinator.emergencyCleanup()
                    self.executor.emergencyReleaseAll()
                }
            }

            self.wakeObserver = center.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.engineQueue.async {
                    self.lastShieldVerifyNs = MonotonicClock.nowNanoseconds()
                    self.shield.reapplyIfEnabled(force: true)
                    self.voiceCoordinator.handleRemoteOrSystemWake()
                }
            }

            self.sessionActiveObserver = center.addObserver(
                forName: NSWorkspace.sessionDidBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.engineQueue.async {
                    self.lastShieldVerifyNs = MonotonicClock.nowNanoseconds()
                    self.shield.reapplyIfEnabled(force: true)
                    self.voiceCoordinator.handleRemoteOrSystemWake()
                }
            }
        }

        if Thread.isMainThread {
            MainActor.assumeIsolated { registerMainObservers() }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated { registerMainObservers() }
            }
        }
    }

    public func stop() {
        lifecycleLock.lock()
        isRunning = false
        lifecycleLock.unlock()

        configStore?.stopWatching()
        keySource.stop()
        voiceCoordinator.stop()
        shield.onStatusChanged = nil
        engineQueue.sync {
            cancelAllTimersLocked()
            processLocked(.resetAll(atNs: MonotonicClock.nowNanoseconds()))
        }
        executor.emergencyReleaseAll()
        _ = shield.disable()

        if Thread.isMainThread {
            MainActor.assumeIsolated { self.teardownMainObserversOnMain() }
        } else {
            DispatchQueue.main.sync {
                MainActor.assumeIsolated { self.teardownMainObserversOnMain() }
            }
        }
    }

    @MainActor
    private func teardownMainObserversOnMain() {
        frontmostMonitor?.stop()
        frontmostMonitor = nil

        let center = NSWorkspace.shared.notificationCenter
        if let sleepObserver {
            center.removeObserver(sleepObserver)
            self.sleepObserver = nil
        }
        if let wakeObserver {
            center.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if let sessionActiveObserver {
            center.removeObserver(sessionActiveObserver)
            self.sessionActiveObserver = nil
        }
    }

    internal func flushEngineQueueForTesting() {
        engineQueue.sync {}
    }

    public func setShieldEnabled(_ enabled: Bool) {
        let result = enabled ? shield.enable() : shield.disable()
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.statusState = result.ok ? .customRoutine(result.detail) : .alert(result.detail)
            self.emitSnapshotLocked()
        }
    }

    public func selectLayer(_ layerID: LayerID) {
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.processLocked(.selectLayer(layerID, atNs: MonotonicClock.nowNanoseconds()))
        }
    }

    public var currentProfile: KeymoteProfile {
        engineQueue.sync { activeProfile }
    }

    public var currentConfigSnapshot: ConfigStateSnapshot {
        engineQueue.sync { configSnapshot }
    }

    public func reloadProfile(_ profile: KeymoteProfile) {
        engineQueue.async { [weak self] in
            guard let self else { return }
            let nextConfigSnap = ConfigStateSnapshot(
                configFileURL: self.configSnapshot.configFileURL,
                schemaFileURL: self.configSnapshot.schemaFileURL,
                isCustomFilePresent: self.configSnapshot.isCustomFilePresent,
                isUsingBuiltinDefault: self.configSnapshot.isUsingBuiltinDefault,
                hasLoadErrors: false,
                errors: [],
                warnings: self.configSnapshot.warnings,
                externalCommands: profile.externalCommands(),
                allowExternalCommands: self.executor.allowExternalCommands,
                lastReloadedAt: Date(),
                lastNotice: self.configSnapshot.lastNotice,
                lastNoticeIsWarning: self.configSnapshot.lastNoticeIsWarning,
                noticeSequence: self.configSnapshot.noticeSequence
            )
            self.applyProfileLocked(profile, configSnapshot: nextConfigSnap)
        }
    }

    public func reloadConfigFromDisk() {
        configStore?.reloadNow(announce: true)
    }

    /// Saves an edited `KeymoteProfile` through `ConfigStore` (atomic minimal diff write + watcher signature sync)
    /// or applies directly in memory when running without a `ConfigStore`.
    @discardableResult
    public func saveProfile(
        _ profile: KeymoteProfile,
        announceHUD: Bool = false,
        createBackup: Bool = false,
        forceOverwriteOnLoadError: Bool = false,
        preserveFullExport: Bool? = nil
    ) -> ConfigSaveResult {
        if let configStore {
            return configStore.save(
                profile: profile,
                announceHUD: announceHUD,
                createBackup: createBackup,
                forceOverwriteOnLoadError: forceOverwriteOnLoadError,
                preserveFullExport: preserveFullExport
            )
        }
        let diags = ProfileValidator.validate(profile: profile, allowExternalCommands: executor.allowExternalCommands)
        let errs = diags.filter { $0.severity == .error }
        guard errs.isEmpty else {
            return ConfigSaveResult(succeeded: false, diagnostics: diags, errorMessage: errs.first?.formattedSummary)
        }
        reloadProfile(profile)
        return ConfigSaveResult(succeeded: true, diagnostics: diags)
    }

    /// Installs or clears a temporary physical-key capture interceptor (used by the Settings GUI so pressing
    /// RC003 buttons highlights/selects keys safely instead of firing system actions like `Cmd+Q`).
    public func setKeyCaptureHandler(_ handler: (@Sendable (PhysicalKeyEdge) -> Bool)?) {
        engineQueue.async { [weak self] in
            guard let self else { return }
            if handler != nil && self.keyCaptureHandler == nil {
                self.cancelAllTimersLocked()
                self.executor.emergencyReleaseAll()
            }
            self.keyCaptureHandler = handler
        }
    }

    /// Flashes a short non-activating HUD status pill message (used e.g. to live-preview `hud.pillPosition`).
    public func flashHUDNotice(_ message: String) {
        guard !message.isEmpty else { return }
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.lastActionNotice = message
            self.actionNoticeSequence &+= 1
            self.emitSnapshotLocked()
        }
    }

    public func ensureStarterConfigFile() throws -> URL {
        if let configStore {
            return try configStore.ensureStarterConfigFile()
        }
        let fallbackStore = ConfigStore()
        return try fallbackStore.ensureStarterConfigFile()
    }

    public func setAllowExternalCommands(_ allowed: Bool) {
        if let configStore {
            configStore.setAllowExternalCommands(allowed)
        } else {
            engineQueue.async { [weak self] in
                guard let self else { return }
                self.executor.allowExternalCommands = allowed
                self.configSnapshot = ConfigStateSnapshot(
                    configFileURL: self.configSnapshot.configFileURL,
                    schemaFileURL: self.configSnapshot.schemaFileURL,
                    isCustomFilePresent: self.configSnapshot.isCustomFilePresent,
                    isUsingBuiltinDefault: self.configSnapshot.isUsingBuiltinDefault,
                    hasLoadErrors: self.configSnapshot.hasLoadErrors,
                    errors: self.configSnapshot.errors,
                    warnings: self.configSnapshot.warnings,
                    externalCommands: self.configSnapshot.externalCommands,
                    allowExternalCommands: allowed,
                    lastReloadedAt: self.configSnapshot.lastReloadedAt,
                    lastNotice: self.configSnapshot.lastNotice,
                    lastNoticeIsWarning: self.configSnapshot.lastNoticeIsWarning,
                    noticeSequence: self.configSnapshot.noticeSequence
                )
                self.emitSnapshotLocked()
            }
        }
    }

    public func exportEffectiveProfileJSON() -> String? {
        let profile = currentProfile
        return try? ProfileCodec.exportJSON(profile: profile)
    }

    public func resetAll() {
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.lastShieldVerifyNs = MonotonicClock.nowNanoseconds()
            self.shield.reapplyIfEnabled(force: true)
            self.processLocked(.resetAll(atNs: MonotonicClock.nowNanoseconds()))
            self.voiceCoordinator.emergencyCleanup()
            self.executor.emergencyReleaseAll()
        }
    }

    public func refreshPermissions() {
        voiceCoordinator.refreshAudioDevices()
        engineQueue.async { [weak self] in
            guard let self else { return }
            if self.deviceInfo != nil {
                self.lastShieldVerifyNs = MonotonicClock.nowNanoseconds()
                self.shield.verifyAndRepairIfNeeded()
            }
            self.emitSnapshotLocked()
        }
    }

    // MARK: - Voice Microphone Source Controls

    public func selectVoiceMicSource(_ source: VoiceMicSource) {
        voiceCoordinator.selectSource(source, announce: true)
    }

    public func cycleVoiceMicSource() {
        voiceCoordinator.cycleVoiceMicSource()
    }

    public func setVoiceRoutingMode(_ mode: VoiceMicRoutingMode) {
        voiceCoordinator.setRoutingMode(mode)
    }

    public func setVoiceFallbackToSystem(_ enabled: Bool) {
        voiceCoordinator.setFallbackToSystem(enabled)
    }

    public func setRemoteMicGainPercent(_ percent: Int) {
        voiceCoordinator.setRemoteMicGainPercent(percent)
    }

    public func requestBluetoothAudio() {
        voiceCoordinator.requestBluetoothConnection()
    }

    public func setToolRouter(_ router: ToolRouter?) {
        executor.toolRouter = router
        if let router {
            let profile = currentProfile
            router.updateToolConfigs(
                gridPointer: profile.gridPointer,
                virtualKeyboard: profile.virtualKeyboard,
                toolPalette: profile.toolPalette,
                appSwitcher: profile.appSwitcher
            )
        }
    }

    public func closeActiveTool() {
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.processLocked(.closeTool(atNs: MonotonicClock.nowNanoseconds()))
        }
    }

    public func performGridAction(at point: CGPoint, action: GridClickAction, dragStart: CGPoint? = nil) {
        executor.synthesizer.performGridAction(at: point, action: action, dragStart: dragStart)
    }

    public func beginAppSwitcherSession() {
        executor.synthesizer.beginAppSwitcher()
    }

    public func stepAppSwitcherSession(forward: Bool) {
        executor.synthesizer.stepAppSwitcher(forward: forward)
    }

    public func hideAppSwitcherSelection() {
        executor.synthesizer.hideSelectedAppInSwitcher()
    }

    public func commitAppSwitcherSession() {
        executor.synthesizer.commitAppSwitcher()
    }

    public func cancelAppSwitcherSession() {
        executor.synthesizer.cancelAppSwitcher()
    }

    /// Unified entry point for executing any `Action` from built-in tools (Virtual Keyboard, future Palette).
    /// Routes `.engine` actions into `KeymoteEngine` and `.input` / `.os` / `.macro` actions into `ActionExecutor`.
    public func performAction(_ action: Action) {
        if case .engine(let engineAction) = action {
            engineQueue.async { [weak self] in
                guard let self else { return }
                self.processLocked(.performEngineAction(engineAction, atNs: MonotonicClock.nowNanoseconds()))
            }
            return
        }
        executor.performAction(action)
    }

    /// Rebuilds localized HUD/tool projections and re-emits a fresh snapshot immediately after a UI language switch.
    public func refreshLocalization() {
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.processLocked(.refreshLocalization(profile: self.activeProfile))
        }
    }

    // MARK: - Internal Engine Dispatch (always on `engineQueue`)

    private func processLocked(_ input: EngineInput) {
        let output = engine.handle(input)
        for effect in output.effects {
            switch effect {
            case .scheduleTimer(let kind, let fireAtNs):
                scheduleTimerLocked(kind: kind, fireAtNs: fireAtNs)
            case .cancelTimer(let kind):
                cancelTimerLocked(kind: kind)
            case .openSettings(let target):
                if let handler = onOpenSettingsRequested {
                    handler(target)
                }
            default:
                executor.execute(effect)
            }
        }
        emitSnapshotLocked(hudOverride: output.hud)
    }

    private func scheduleTimerLocked(kind: TimerKind, fireAtNs: UInt64) {
        cancelTimerLocked(kind: kind)
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: engineQueue)
        timer.schedule(deadline: DispatchTime(uptimeNanoseconds: fireAtNs), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.timers.removeValue(forKey: kind)
            if kind == .overlayIdle {
                self.cancelOverlayIdleWarningsLocked()
            }
            self.processLocked(.timerFired(kind, atNs: MonotonicClock.nowNanoseconds()))
        }
        timers[kind] = timer
        timer.resume()

        if kind == .overlayIdle {
            scheduleOverlayIdleWarningsLocked(deadlineNs: fireAtNs)
        }
    }

    private func cancelTimerLocked(kind: TimerKind) {
        if let existing = timers.removeValue(forKey: kind) {
            existing.cancel()
        }
        if kind == .overlayIdle {
            cancelOverlayIdleWarningsLocked()
        }
    }

    private func cancelAllTimersLocked() {
        for (_, timer) in timers {
            timer.cancel()
        }
        timers.removeAll()
        cancelOverlayIdleWarningsLocked()
    }

    private func scheduleOverlayIdleWarningsLocked(deadlineNs: UInt64) {
        cancelOverlayIdleWarningsLocked()
        let nowNs = MonotonicClock.nowNanoseconds()
        pendingOverlayIdleWarnings = OverlayIdleCountdown.checkpoints(startNs: nowNs, deadlineNs: deadlineNs)
        armNextOverlayIdleWarningLocked()
    }

    private func cancelOverlayIdleWarningsLocked() {
        overlayIdleWarningTimer?.cancel()
        overlayIdleWarningTimer = nil
        pendingOverlayIdleWarnings.removeAll()
        overlayIdleCountdownSeconds = nil
    }

    private func armNextOverlayIdleWarningLocked() {
        overlayIdleWarningTimer?.cancel()
        overlayIdleWarningTimer = nil
        guard let next = pendingOverlayIdleWarnings.first else { return }

        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: engineQueue)
        timer.schedule(deadline: DispatchTime(uptimeNanoseconds: next.fireAtNs), leeway: .milliseconds(5))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.overlayIdleWarningTimer = nil
            guard !self.pendingOverlayIdleWarnings.isEmpty else { return }
            let fired = self.pendingOverlayIdleWarnings.removeFirst()

            let hud = self.engine.hudSnapshot
            guard hud.activeToolID != nil || hud.isOverviewInteractive else {
                self.cancelOverlayIdleWarningsLocked()
                return
            }
            if self.engine.isActivelyHoldingAnyKey {
                // Suppress countdown pill while the user is actively holding a key (e.g., Voice PTT / tool repeat).
                self.armNextOverlayIdleWarningLocked()
                return
            }

            self.overlayIdleCountdownSeconds = fired.remainingSeconds
            self.overlayIdleCountdownSequence &+= 1
            self.armNextOverlayIdleWarningLocked()
            self.emitSnapshotLocked(hudOverride: hud)
        }
        overlayIdleWarningTimer = timer
        timer.resume()
    }

    private func applyProfileLocked(_ profile: KeymoteProfile, configSnapshot newConfigSnap: ConfigStateSnapshot) {
        activeProfile = profile
        configSnapshot = newConfigSnap
        executor.allowExternalCommands = newConfigSnap.allowExternalCommands
        cancelAllTimersLocked()
        processLocked(.reloadProfile(profile, atNs: MonotonicClock.nowNanoseconds()))
        executor.emergencyReleaseAll()
        voiceCoordinator.emergencyCleanup()
        voiceCoordinator.applyTimingConfig(profile.voiceTiming)
        executor.toolRouter?.updateToolConfigs(
            gridPointer: profile.gridPointer,
            virtualKeyboard: profile.virtualKeyboard,
            toolPalette: profile.toolPalette,
            appSwitcher: profile.appSwitcher
        )
        emitSnapshotLocked()
    }

    private func emitSnapshotLocked(hudOverride: HUDSnapshot? = nil) {
        guard let observer = onStateChanged else { return }
        let snap = RuntimeStateSnapshot(
            device: deviceInfo,
            permissions: Permissions.currentSnapshot(),
            shieldActive: shield.isActive,
            statusMessage: statusState.localizedMessage,
            statusIsAlert: statusState.isAlert,
            hud: hudOverride ?? engine.hudSnapshot,
            hudConfig: activeProfile.hud,
            voice: voiceSnapshot,
            config: configSnapshot,
            frontmostBundleID: lastExternalFrontmostBundleID,
            actionNotice: lastActionNotice,
            actionNoticeSequence: actionNoticeSequence,
            overlayIdleCountdownSeconds: overlayIdleCountdownSeconds,
            overlayIdleCountdownSequence: overlayIdleCountdownSequence
        )
        observer(snap)
    }
}
