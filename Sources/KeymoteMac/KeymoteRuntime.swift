import AppKit
import Foundation
import KeymoteCore

public struct RuntimeStateSnapshot: Equatable, Sendable {
    public let device: RC003DeviceInfo?
    public let permissions: PermissionSnapshot
    public let shieldActive: Bool
    public let statusMessage: String
    public let hud: HUDSnapshot

    public init(
        device: RC003DeviceInfo?,
        permissions: PermissionSnapshot,
        shieldActive: Bool,
        statusMessage: String,
        hud: HUDSnapshot
    ) {
        self.device = device
        self.permissions = permissions
        self.shieldActive = shieldActive
        self.statusMessage = statusMessage
        self.hud = hud
    }
}

/// Coordinates `KeyEventSource`, `NativeKeyShield`, `FrontmostAppMonitor`,
/// monotonic timers, `KeymoteEngine`, and `ActionExecutor`.
public final class KeymoteRuntime: @unchecked Sendable {
    private let engineQueue = DispatchQueue(label: "keymote.runtime.engine", qos: .userInteractive)
    private let keySource: KeyEventSource
    private let shield: NativeKeyShield
    private let executor: ActionExecutor
    private var engine: KeymoteEngine
    private var timers: [TimerKind: DispatchSourceTimer] = [:]

    private var frontmostMonitor: FrontmostAppMonitor?
    private var sleepObserver: NSObjectProtocol?

    private var deviceInfo: RC003DeviceInfo?
    private var statusMessage: String = "正在初始化…"
    private var onStateChanged: (@Sendable (RuntimeStateSnapshot) -> Void)?

    public init(
        keymap: Keymap = DefaultKeymap.make(),
        keySource: KeyEventSource = RC003HIDSource(),
        shield: NativeKeyShield = NativeKeyShield(),
        executor: ActionExecutor = ActionExecutor()
    ) {
        self.engine = KeymoteEngine(keymap: keymap)
        self.keySource = keySource
        self.shield = shield
        self.executor = executor
    }

    public func setStateObserver(_ observer: @escaping @Sendable (RuntimeStateSnapshot) -> Void) {
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.onStateChanged = observer
            self.emitSnapshotLocked()
        }
    }

    public func start(enableShield: Bool = true) {
        keySource.onKeyEdges = { [weak self] edges in
            guard let self else { return }
            self.engineQueue.async {
                for edge in edges {
                    self.processLocked(.keyEdge(edge))
                }
            }
        }

        keySource.onConnectionChanged = { [weak self] info in
            guard let self else { return }
            self.engineQueue.async {
                self.deviceInfo = info
                if info == nil {
                    self.processLocked(.deviceDisconnected(atNs: MonotonicClock.nowNanoseconds()))
                    self.executor.emergencyReleaseAll()
                } else {
                    self.emitSnapshotLocked()
                }
            }
        }

        keySource.onStatusMessage = { [weak self] msg in
            guard let self else { return }
            self.engineQueue.async {
                self.statusMessage = msg
                self.emitSnapshotLocked()
            }
        }

        if enableShield {
            let res = shield.enable()
            engineQueue.async { [weak self] in
                guard let self else { return }
                if !res.ok {
                    self.statusMessage = res.detail
                }
                self.emitSnapshotLocked()
            }
        }

        keySource.start()

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let monitor = FrontmostAppMonitor { [weak self] bundleID in
                guard let self else { return }
                self.engineQueue.async {
                    self.processLocked(.frontmostAppChanged(bundleID: bundleID, atNs: MonotonicClock.nowNanoseconds()))
                }
            }
            monitor.start()
            self.frontmostMonitor = monitor

            self.sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.engineQueue.async {
                    self.processLocked(.deviceDisconnected(atNs: MonotonicClock.nowNanoseconds()))
                    self.executor.emergencyReleaseAll()
                }
            }
        }
    }

    public func stop() {
        keySource.stop()
        engineQueue.sync {
            cancelAllTimersLocked()
            processLocked(.resetAll(atNs: MonotonicClock.nowNanoseconds()))
        }
        executor.emergencyReleaseAll()
        _ = shield.disable()

        if Thread.isMainThread {
            MainActor.assumeIsolated {
                frontmostMonitor?.stop()
                frontmostMonitor = nil
            }
        } else {
            DispatchQueue.main.sync {
                MainActor.assumeIsolated {
                    frontmostMonitor?.stop()
                    frontmostMonitor = nil
                }
            }
        }

        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
            self.sleepObserver = nil
        }
    }

    public func setShieldEnabled(_ enabled: Bool) {
        let result = enabled ? shield.enable() : shield.disable()
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.statusMessage = result.detail
            self.emitSnapshotLocked()
        }
    }

    public func selectLockedLayer(_ layerID: LayerID?) {
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.processLocked(.selectLockedLayer(layerID, atNs: MonotonicClock.nowNanoseconds()))
        }
    }

    public func reloadKeymap(_ keymap: Keymap) {
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.processLocked(.reloadKeymap(keymap, atNs: MonotonicClock.nowNanoseconds()))
        }
    }

    public func resetAll() {
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.processLocked(.resetAll(atNs: MonotonicClock.nowNanoseconds()))
            self.executor.emergencyReleaseAll()
        }
    }

    public func refreshPermissions() {
        engineQueue.async { [weak self] in
            self?.emitSnapshotLocked()
        }
    }

    public func setToolRouter(_ router: ToolRouter?) {
        executor.toolRouter = router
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

    // MARK: - Internal Engine Dispatch (always on `engineQueue`)

    private func processLocked(_ input: EngineInput) {
        let output = engine.handle(input)
        for effect in output.effects {
            switch effect {
            case .scheduleTimer(let kind, let fireAtNs):
                scheduleTimerLocked(kind: kind, fireAtNs: fireAtNs)
            case .cancelTimer(let kind):
                cancelTimerLocked(kind: kind)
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
            self.processLocked(.timerFired(kind, atNs: MonotonicClock.nowNanoseconds()))
        }
        timers[kind] = timer
        timer.resume()
    }

    private func cancelTimerLocked(kind: TimerKind) {
        if let existing = timers.removeValue(forKey: kind) {
            existing.cancel()
        }
    }

    private func cancelAllTimersLocked() {
        for (_, timer) in timers {
            timer.cancel()
        }
        timers.removeAll()
    }

    private func emitSnapshotLocked(hudOverride: HUDSnapshot? = nil) {
        guard let observer = onStateChanged else { return }
        let snap = RuntimeStateSnapshot(
            device: deviceInfo,
            permissions: Permissions.currentSnapshot(),
            shieldActive: shield.isActive,
            statusMessage: statusMessage,
            hud: hudOverride ?? engine.hudSnapshot
        )
        observer(snap)
    }
}
