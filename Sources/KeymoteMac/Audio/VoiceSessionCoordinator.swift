import Foundation
import KeymoteCore

/// Key-synthesis hooks injected into `VoiceSessionCoordinator` (backed by `CGEventKeySynthesizer` in production).
public protocol VoiceChordSynthesizing: AnyObject, Sendable {
    func tapVoiceChord(_ chord: KeyChord, tapCount: Int)
    func beginVoiceHoldChord(_ chord: KeyChord)
    func endVoiceHoldChord(_ chord: KeyChord)
}

public extension VoiceChordSynthesizing {
    func tapVoiceChord(_ chord: KeyChord) {
        tapVoiceChord(chord, tapCount: 1)
    }
}

/// Coordinates voice microphone source selection, scoped macOS default input switching + guaranteed restore,
/// BLE ATVV pre-roll/drain buffering, HTT-only enforcement for RC003 remote mic, and 60s hardware cap protection.
public final class VoiceSessionCoordinator: VoiceActionHandling, @unchecked Sendable {
    private let queue = DispatchQueue(label: "keymote.voice.coordinator", qos: .userInteractive)
    private let configStorageKey = "keymote.voice.mic.config.v1"

    private let audioRouter: AudioInputRouting
    private let virtualMic: VirtualMicOutputSink
    private let bleSource: BLEAudioSource
    private let defaults: UserDefaults
    private weak var chordSynthesizer: VoiceChordSynthesizing?

    private var config: VoiceMicConfig
    private var availableInputs: [AudioInputDeviceInfo] = []
    private var activeVirtualMic: AudioInputDeviceInfo?
    private var isKeymoteDriverInstalled: Bool = false
    private var bleState: BLEAudioConnectionState = .idle
    private var battery: RC003BatteryStatus = RC003BatteryStatus()

    // Session state
    private var isToggleSessionActive: Bool = false
    private var isPushToTalkActive: Bool = false
    private var activePTTChord: KeyChord?
    private var activePTTUsesRemoteMic: Bool = false
    private var isRemoteMicStreaming: Bool = false
    private var remoteStreamStartTime: Date?
    private var remoteStreamElapsedSec: Int?
    private var elapsedTimer: DispatchSourceTimer?

    // Pre-roll buffer captures decoded ATVV samples between physical keyDown and holdMs activation.
    private var preRollBuffer: [Float] = []

    // Scoped default input switch tracking
    private var savedPreviousDefaultInputUID: String?
    private var switchedTargetInputUID: String?
    private var pendingRestoreWorkItem: DispatchWorkItem?

    private var lastNotice: String?
    private var lastNoticeIsWarning: Bool = false
    private var noticeSequence: UInt64 = 0
    private var onSnapshotChanged: (@Sendable (VoiceSessionSnapshot) -> Void)?

    public init(
        audioRouter: AudioInputRouting = CoreAudioInputDeviceManager(),
        virtualMic: VirtualMicOutputSink = CoreAudioVirtualMicOutput(),
        bleSource: BLEAudioSource = RC003BLEAudioSource(),
        defaults: UserDefaults = .standard,
        initialConfig: VoiceMicConfig? = nil
    ) {
        self.audioRouter = audioRouter
        self.virtualMic = virtualMic
        self.bleSource = bleSource
        self.defaults = defaults
        self.config = Self.sanitizedConfig(initialConfig ?? Self.loadConfig(from: defaults, key: configStorageKey))
    }

    public func setChordSynthesizer(_ synthesizer: VoiceChordSynthesizing?) {
        queue.sync {
            self.chordSynthesizer = synthesizer
        }
    }

    public func setStateObserver(_ observer: @escaping @Sendable (VoiceSessionSnapshot) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            self.onSnapshotChanged = observer
            self.emitSnapshotLocked()
        }
    }

    public var currentSnapshot: VoiceSessionSnapshot {
        queue.sync {
            makeSnapshotLocked()
        }
    }

    public func start() {
        queue.async { [weak self] in
            guard let self else { return }
            self.refreshAudioDevicesLocked()
            self.bleSource.setGainPercent(self.config.remoteMicGainPercent)

            self.audioRouter.startObservingChanges { [weak self] in
                guard let self else { return }
                self.queue.async { [weak self] in
                    self?.refreshAudioDevicesLocked()
                }
            }

            self.bleSource.onStateChanged = { [weak self] state in
                guard let self else { return }
                self.queue.async { [weak self] in
                    self?.bleState = state
                    self?.emitSnapshotLocked()
                }
            }
            self.bleSource.onBatteryChanged = { [weak self] battery in
                guard let self else { return }
                self.queue.async { [weak self] in
                    self?.battery = battery
                    self?.emitSnapshotLocked()
                }
            }
            self.bleSource.onStreamStarted = { [weak self] _ in
                guard let self else { return }
                self.queue.async { [weak self] in
                    self?.handleBLEStreamStartedLocked()
                }
            }
            self.bleSource.onAudioFrame = { [weak self] samples in
                guard let self else { return }
                self.queue.async { [weak self] in
                    self?.handleBLEAudioFrameLocked(samples)
                }
            }
            self.bleSource.onStreamStopped = { [weak self] _ in
                guard let self else { return }
                self.queue.async { [weak self] in
                    self?.handleBLEStreamStoppedLocked()
                }
            }

            // Quietly start BLE only when already authorized (avoids surprise permission dialogs on launch).
            self.bleSource.startIfAuthorized()
            self.emitSnapshotLocked()
        }
    }

    public func stop() {
        audioRouter.stopObservingChanges()
        bleSource.stop()
        queue.sync {
            emergencyCleanupLocked(announceNotice: nil)
        }
    }

    public func refreshAudioDevices() {
        queue.async { [weak self] in
            self?.refreshAudioDevicesLocked()
        }
    }

    public func requestBluetoothConnection() {
        queue.async { [weak self] in
            guard let self else { return }
            self.bleSource.setGainPercent(self.config.remoteMicGainPercent)
            self.bleSource.start(requestPermissionIfNeeded: true)
            self.emitSnapshotLocked()
        }
    }

    public func handleRemoteOrSystemWake() {
        queue.async { [weak self] in
            guard let self else { return }
            self.refreshAudioDevicesLocked(emit: false)
            self.bleSource.pokeReconnectIfActive()
            self.emitSnapshotLocked()
        }
    }

    // MARK: - Configuration & Source Selection

    public func selectSource(_ source: VoiceMicSource, announce: Bool = true) {
        queue.async { [weak self] in
            guard let self else { return }
            self.selectSourceLocked(source, announce: announce)
        }
    }

    public func setRoutingMode(_ mode: VoiceMicRoutingMode) {
        queue.async { [weak self] in
            guard let self else { return }
            self.config.routingMode = mode
            self.persistConfigLocked()
            self.emitSnapshotLocked()
        }
    }

    public func setFallbackToSystem(_ enabled: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            self.config.fallbackToSystemWhenUnavailable = enabled
            self.persistConfigLocked()
            self.emitSnapshotLocked()
        }
    }

    public func setRemoteMicGainPercent(_ percent: Int) {
        queue.async { [weak self] in
            guard let self else { return }
            self.config.remoteMicGainPercent = min(400, max(50, percent))
            self.bleSource.setGainPercent(self.config.remoteMicGainPercent)
            self.persistConfigLocked()
            self.emitSnapshotLocked()
        }
    }

    /// Applies static session timing & fallback policy from declarative external config
    /// WITHOUT touching runtime user preferences (`selectedSource`, `routingMode`, `remoteMicGainPercent`).
    public func applyTimingConfig(_ timing: VoiceTimingConfig) {
        queue.async { [weak self] in
            guard let self else { return }
            self.config.fallbackToSystemWhenUnavailable = timing.fallbackToSystemWhenUnavailable
            self.config.commitGraceMs = max(0, timing.commitGraceMs)
            self.config.drainTimeoutMs = max(50, timing.drainTimeoutMs)
            self.config.preRollMaxMs = max(200, timing.preRollMaxMs)
            self.emitSnapshotLocked()
        }
    }

    // MARK: - VoiceActionHandling

    public func handleVoiceToggle(chord: KeyChord, tapCount: Int = 1) {
        let count = max(1, tapCount)
        queue.async { [weak self] in
            self?.handleVoiceToggleLocked(chord: chord, tapCount: count)
        }
    }

    public func beginVoicePushToTalk(chord: KeyChord) {
        queue.async { [weak self] in
            self?.beginVoicePushToTalkLocked(chord: chord)
        }
    }

    public func endVoicePushToTalk(chord: KeyChord) {
        queue.async { [weak self] in
            self?.endVoicePushToTalkLocked(chord: chord)
        }
    }

    public func cycleVoiceMicSource() {
        queue.async { [weak self] in
            guard let self else { return }
            self.refreshAudioDevicesLocked(emit: false)
            let next = VoiceMicSourceResolver.nextCycledSource(
                current: self.config.selectedSource,
                availableInputs: self.availableInputs,
                activeVirtualMic: self.activeVirtualMic
            )
            self.selectSourceLocked(next, announce: true)
        }
    }

    public func setVoiceMicSource(_ source: VoiceMicSource) {
        selectSource(source, announce: true)
    }

    public func emergencyCleanup() {
        queue.sync {
            emergencyCleanupLocked(announceNotice: nil)
        }
    }

    internal func flushForTesting() {
        queue.sync {}
        queue.sync {}
    }

    // MARK: - Core Voice Session State Machine (`queue` only)

    private func selectSourceLocked(_ source: VoiceMicSource, announce: Bool) {
        // Switching mic source while a toggle dictation session was active restores any scoped input cleanly.
        if isToggleSessionActive {
            isToggleSessionActive = false
            restoreDefaultInputImmediatelyLocked()
        }
        config.selectedSource = source
        persistConfigLocked()

        if source.isRemoteMic {
            bleSource.setGainPercent(config.remoteMicGainPercent)
            bleSource.start(requestPermissionIfNeeded: true)
            if let virtualUID = activeVirtualMic?.uid {
                _ = virtualMic.prepare(targetDeviceUID: virtualUID)
            }
        }
        if announce {
            let label = makeSnapshotLocked().formattedSourceLabel(source)
            postNoticeLocked(L10n.tr("voice.notice.sourceSelected", label), isWarning: false)
        }
        emitSnapshotLocked()
    }

    private func handleVoiceToggleLocked(chord: KeyChord, tapCount: Int) {
        refreshAudioDevicesLocked(emit: false)

        // If a toggle session is already active, closing it always fires the toggle chord & restores mic.
        if isToggleSessionActive {
            isToggleSessionActive = false
            chordSynthesizer?.tapVoiceChord(chord, tapCount: tapCount)
            scheduleRestoreDefaultInputLocked(afterMs: config.commitGraceMs)
            emitSnapshotLocked()
            return
        }

        let resolved = VoiceMicSourceResolver.resolve(
            config: config,
            availableInputs: availableInputs,
            activeVirtualMic: activeVirtualMic,
            bleReady: bleState.isReadyForAudio
        )

        switch resolved {
        case .remoteMic:
            // Verified RC003 hardware constraint: HTT-only (MIC_OPEN produces no audio).
            // Discard brief pre-roll and remind user to hold for remote mic.
            preRollBuffer.removeAll(keepingCapacity: true)
            postNoticeLocked(L10n.tr("voice.notice.remoteHoldToTalk"), isWarning: true)
            emitSnapshotLocked()

        case .unavailable(let reason):
            preRollBuffer.removeAll(keepingCapacity: true)
            postNoticeLocked(reason, isWarning: true)
            emitSnapshotLocked()

        case .systemDefault(let fallbackReason):
            if let fallbackReason {
                postNoticeLocked(fallbackReason, isWarning: true)
            }
            chordSynthesizer?.tapVoiceChord(chord, tapCount: tapCount)
            emitSnapshotLocked()

        case .physicalDevice(let device):
            cancelPendingRestoreLocked()
            if config.routingMode == .scopedDefaultSwitch {
                switchDefaultInputTemporarilyLocked(to: device.uid)
            }
            isToggleSessionActive = true
            chordSynthesizer?.tapVoiceChord(chord, tapCount: tapCount)
            emitSnapshotLocked()
        }
    }

    private func beginVoicePushToTalkLocked(chord: KeyChord) {
        cancelPendingRestoreLocked()
        refreshAudioDevicesLocked(emit: false)

        // Close any lingering toggle marker before entering PTT
        isToggleSessionActive = false

        let resolved = VoiceMicSourceResolver.resolve(
            config: config,
            availableInputs: availableInputs,
            activeVirtualMic: activeVirtualMic,
            bleReady: bleState.isReadyForAudio
        )

        switch resolved {
        case .unavailable(let reason):
            preRollBuffer.removeAll(keepingCapacity: true)
            postNoticeLocked(reason, isWarning: true)
            emitSnapshotLocked()

        case .systemDefault(let fallbackReason):
            if let fallbackReason {
                postNoticeLocked(fallbackReason, isWarning: true)
            }
            isPushToTalkActive = true
            activePTTChord = chord
            activePTTUsesRemoteMic = false
            chordSynthesizer?.beginVoiceHoldChord(chord)
            emitSnapshotLocked()

        case .physicalDevice(let device):
            if config.routingMode == .scopedDefaultSwitch {
                switchDefaultInputTemporarilyLocked(to: device.uid)
            }
            isPushToTalkActive = true
            activePTTChord = chord
            activePTTUsesRemoteMic = false
            chordSynthesizer?.beginVoiceHoldChord(chord)
            emitSnapshotLocked()

        case .remoteMic(let virtualDev):
            let prepared = virtualMic.prepare(targetDeviceUID: virtualDev.uid)
            guard prepared else {
                if config.fallbackToSystemWhenUnavailable {
                    postNoticeLocked(L10n.tr("voice.notice.virtualMicInitFailedFallback"), isWarning: true)
                    isPushToTalkActive = true
                    activePTTChord = chord
                    activePTTUsesRemoteMic = false
                    chordSynthesizer?.beginVoiceHoldChord(chord)
                } else {
                    postNoticeLocked(L10n.tr("voice.notice.virtualMicInitFailed"), isWarning: true)
                }
                emitSnapshotLocked()
                return
            }

            if config.routingMode == .scopedDefaultSwitch {
                switchDefaultInputTemporarilyLocked(to: virtualDev.uid)
            }
            isPushToTalkActive = true
            activePTTChord = chord
            activePTTUsesRemoteMic = true
            chordSynthesizer?.beginVoiceHoldChord(chord)

            if !preRollBuffer.isEmpty {
                let buffered = preRollBuffer
                preRollBuffer.removeAll(keepingCapacity: true)
                _ = virtualMic.enqueue(floatSamples: buffered)
            }
            startElapsedTimerLocked()
            emitSnapshotLocked()
        }
    }

    private func endVoicePushToTalkLocked(chord: KeyChord, noticeOverride: String? = nil, noticeIsWarning: Bool = false) {
        guard isPushToTalkActive else { return }

        let chordToRelease = activePTTChord ?? chord
        let usedRemoteMic = activePTTUsesRemoteMic
        isPushToTalkActive = false
        activePTTChord = nil
        activePTTUsesRemoteMic = false
        stopElapsedTimerLocked()

        if let noticeOverride {
            postNoticeLocked(noticeOverride, isWarning: noticeIsWarning)
        }
        emitSnapshotLocked()

        if usedRemoteMic {
            let drainMs = config.drainTimeoutMs
            let graceMs = config.commitGraceMs
            virtualMic.drain(timeoutMs: drainMs) { [weak self] in
                guard let self else { return }
                self.queue.async {
                    self.chordSynthesizer?.endVoiceHoldChord(chordToRelease)
                    if !self.isPushToTalkActive && !self.isToggleSessionActive {
                        self.scheduleRestoreDefaultInputLocked(afterMs: graceMs)
                    }
                }
            }
        } else {
            chordSynthesizer?.endVoiceHoldChord(chordToRelease)
            scheduleRestoreDefaultInputLocked(afterMs: config.commitGraceMs)
        }
    }

    // MARK: - BLE ATVV Stream Callbacks (`queue` only)

    private func handleBLEStreamStartedLocked() {
        isRemoteMicStreaming = true
        remoteStreamStartTime = Date()
        preRollBuffer.removeAll(keepingCapacity: true)

        if config.selectedSource.isRemoteMic, let virtualUID = activeVirtualMic?.uid {
            _ = virtualMic.prepare(targetDeviceUID: virtualUID)
        }
        emitSnapshotLocked()
    }

    private func handleBLEAudioFrameLocked(_ samples: [Float]) {
        guard !samples.isEmpty else { return }

        if isPushToTalkActive && activePTTUsesRemoteMic {
            _ = virtualMic.enqueue(floatSamples: samples)
            return
        }

        // Capture pre-roll while user is pressing Voice key before `holdMs` (220ms) completes.
        if config.selectedSource.isRemoteMic {
            let maxSamples = Int(ATVVProtocol.expectedSampleRate) * config.preRollMaxMs / 1000
            preRollBuffer.append(contentsOf: samples)
            if preRollBuffer.count > maxSamples {
                preRollBuffer.removeFirst(preRollBuffer.count - maxSamples)
            }
        }
    }

    private func handleBLEStreamStoppedLocked() {
        let elapsed = remoteStreamStartTime.map { Int(Date().timeIntervalSince($0)) } ?? 0
        isRemoteMicStreaming = false
        remoteStreamStartTime = nil
        preRollBuffer.removeAll(keepingCapacity: true)

        // If RC003 ended the ATVV stream while user is still holding PTT (e.g. ~60s firmware limit),
        // release the dictation hotkey & restore system default mic immediately so dictation submits cleanly.
        if isPushToTalkActive && activePTTUsesRemoteMic, let chord = activePTTChord {
            let hitCap = elapsed >= (ATVVProtocol.firmwareSessionCapSeconds - 5)
            let msg = hitCap
                ? L10n.tr("voice.notice.remoteCapReached")
                : L10n.tr("voice.notice.remoteStopped")
            endVoicePushToTalkLocked(chord: chord, noticeOverride: msg, noticeIsWarning: hitCap)
            return
        }
        stopElapsedTimerLocked()
        emitSnapshotLocked()
    }

    // MARK: - Scoped Default Input Switching

    private func switchDefaultInputTemporarilyLocked(to targetUID: String) {
        cancelPendingRestoreLocked()
        if savedPreviousDefaultInputUID == nil {
            let currentDefault = audioRouter.defaultInputDeviceUID()
            if currentDefault != targetUID {
                savedPreviousDefaultInputUID = currentDefault
            }
        }
        if audioRouter.defaultInputDeviceUID() != targetUID {
            if audioRouter.setDefaultInputDevice(uid: targetUID) {
                switchedTargetInputUID = targetUID
            }
        }
    }

    private func scheduleRestoreDefaultInputLocked(afterMs: Int) {
        guard savedPreviousDefaultInputUID != nil else { return }
        cancelPendingRestoreLocked()
        if afterMs <= 0 {
            restoreDefaultInputImmediatelyLocked()
            return
        }
        let item = DispatchWorkItem { [weak self] in
            self?.restoreDefaultInputImmediatelyLocked()
        }
        pendingRestoreWorkItem = item
        queue.asyncAfter(deadline: .now() + .milliseconds(afterMs), execute: item)
    }

    private func cancelPendingRestoreLocked() {
        pendingRestoreWorkItem?.cancel()
        pendingRestoreWorkItem = nil
    }

    private func restoreDefaultInputImmediatelyLocked() {
        cancelPendingRestoreLocked()
        guard let previousUID = savedPreviousDefaultInputUID else {
            switchedTargetInputUID = nil
            return
        }
        savedPreviousDefaultInputUID = nil
        switchedTargetInputUID = nil
        _ = audioRouter.setDefaultInputDevice(uid: previousUID)
    }

    // MARK: - Elapsed Timer & Emergency Cleanup

    private func startElapsedTimerLocked() {
        stopElapsedTimerLocked()
        remoteStreamElapsedSec = 0
        let start = remoteStreamStartTime ?? Date()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .seconds(1), repeating: .seconds(1))
        timer.setEventHandler { [weak self] in
            guard let self, self.isPushToTalkActive && self.activePTTUsesRemoteMic else { return }
            let elapsed = max(0, Int(Date().timeIntervalSince(start)))
            self.remoteStreamElapsedSec = elapsed
            if elapsed == 55 {
                self.postNoticeLocked(L10n.tr("voice.notice.remoteRemaining5s"), isWarning: true)
            }
            self.emitSnapshotLocked()
        }
        elapsedTimer = timer
        timer.resume()
    }

    private func stopElapsedTimerLocked() {
        elapsedTimer?.cancel()
        elapsedTimer = nil
        remoteStreamElapsedSec = nil
    }

    private func emergencyCleanupLocked(announceNotice: String?) {
        stopElapsedTimerLocked()
        preRollBuffer.removeAll(keepingCapacity: true)
        virtualMic.flushAndStop()

        if let heldChord = activePTTChord, isPushToTalkActive {
            chordSynthesizer?.endVoiceHoldChord(heldChord)
        }
        isPushToTalkActive = false
        activePTTChord = nil
        activePTTUsesRemoteMic = false
        isToggleSessionActive = false
        isRemoteMicStreaming = false
        remoteStreamStartTime = nil

        restoreDefaultInputImmediatelyLocked()

        if let announceNotice {
            postNoticeLocked(announceNotice)
        }
        emitSnapshotLocked()
    }

    // MARK: - Device Catalog & Persistence

    private func refreshAudioDevicesLocked(emit: Bool = true) {
        let devices = audioRouter.listDevices()
        availableInputs = devices
        activeVirtualMic = VirtualMicDriverSpec.selectLoopbackDevice(from: devices)
        isKeymoteDriverInstalled = audioRouter.isKeymoteDriverInstalledOnDisk() ||
            devices.contains(where: \.isKeymoteVirtualMic)
        if emit {
            emitSnapshotLocked()
        }
    }

    private func postNoticeLocked(_ text: String, isWarning: Bool = false) {
        noticeSequence &+= 1
        lastNotice = text
        lastNoticeIsWarning = isWarning
    }

    private func persistConfigLocked() {
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: configStorageKey)
        }
    }

    private static func loadConfig(from defaults: UserDefaults, key: String) -> VoiceMicConfig {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(VoiceMicConfig.self, from: data) else {
            return VoiceMicConfig()
        }
        return decoded
    }

    private static func sanitizedConfig(_ config: VoiceMicConfig) -> VoiceMicConfig {
        var copy = config
        if case .audioDevice(let uid, let name) = copy.selectedSource,
           AudioInputDeviceInfo.isSystemInternalAggregateIdentifier(uid) ||
           AudioInputDeviceInfo.isSystemInternalAggregateIdentifier(name) {
            copy.selectedSource = .systemDefault
        }
        return copy
    }

    private func makeSnapshotLocked() -> VoiceSessionSnapshot {
        VoiceSessionSnapshot(
            config: config,
            availableInputs: availableInputs,
            activeVirtualMic: activeVirtualMic,
            isKeymoteDriverInstalled: isKeymoteDriverInstalled,
            bleState: bleState,
            battery: battery,
            isToggleSessionActive: isToggleSessionActive,
            isPushToTalkActive: isPushToTalkActive,
            isRemoteMicStreaming: isRemoteMicStreaming,
            remoteStreamElapsedSec: remoteStreamElapsedSec,
            lastNotice: lastNotice,
            lastNoticeIsWarning: lastNoticeIsWarning,
            noticeSequence: noticeSequence
        )
    }

    private func emitSnapshotLocked() {
        guard let observer = onSnapshotChanged else { return }
        observer(makeSnapshotLocked())
    }
}
