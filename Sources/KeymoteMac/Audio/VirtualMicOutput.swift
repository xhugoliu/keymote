import AudioToolbox
import AVFoundation
import CoreAudio
import Foundation
import KeymoteCore

/// Abstraction for feeding decoded 16 kHz mono Float32 PCM into the target virtual microphone loopback output.
public protocol VirtualMicOutputSink: AnyObject, Sendable {
    var boundDeviceUID: String? { get }
    @discardableResult
    func prepare(targetDeviceUID: String) -> Bool
    @discardableResult
    func enqueue(floatSamples: [Float]) -> Bool
    func drain(timeoutMs: Int, completion: @escaping @Sendable () -> Void)
    func flushAndStop()
}

/// Drives a CoreAudio loopback virtual microphone (`KeymoteMic.driver`, or compatible fallback loopback)
/// using `AVAudioEngine` + `AVAudioPlayerNode` bound directly to the target device via `AudioUnitSetProperty`,
/// never modifying macOS's default output device.
public final class CoreAudioVirtualMicOutput: VirtualMicOutputSink, @unchecked Sendable {
    private let audioQueue = DispatchQueue(label: "keymote.audio.virtualmic", qos: .userInteractive)
    private let stateLock = NSLock()

    private let sourceFormat: AVAudioFormat
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var configChangeObserver: NSObjectProtocol?
    private var currentDeviceUID: String?
    private var needsReconfigure: Bool = false

    private var playbackGeneration: UInt64 = 0
    private var pendingBuffers: Int = 0
    private var pendingDrainCompletion: (@Sendable () -> Void)?
    private var pendingDrainTimeout: DispatchWorkItem?

    public init() {
        // 16 kHz 2-channel non-interleaved Float32 duplicates mono RC003 PCM to L+R so stereo loopback
        // drivers (`KeymoteMic`, `BlackHole 2ch`, `MiRemoteV 2ch`) get full-level audio on both channels.
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: ATVVProtocol.expectedSampleRate,
            channels: 2,
            interleaved: false
        ) else {
            fatalError("Failed to create 16 kHz Float32 AVAudioFormat")
        }
        self.sourceFormat = format
    }

    deinit {
        flushAndStop()
    }

    public var boundDeviceUID: String? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return currentDeviceUID
    }

    @discardableResult
    public func prepare(targetDeviceUID: String) -> Bool {
        audioQueue.sync {
            prepareLocked(targetDeviceUID: targetDeviceUID)
        }
    }

    @discardableResult
    public func enqueue(floatSamples: [Float]) -> Bool {
        guard !floatSamples.isEmpty else { return false }

        stateLock.lock()
        let targetUID = currentDeviceUID
        let generation = playbackGeneration
        pendingBuffers += 1
        stateLock.unlock()

        audioQueue.async { [weak self] in
            guard let self else { return }
            if self.needsReconfigure || self.engine?.isRunning != true, let targetUID {
                _ = self.prepareLocked(targetDeviceUID: targetUID)
            }
            guard let player = self.player, let engine = self.engine, engine.isRunning else {
                self.decrementPendingBuffer(expectedGeneration: generation)
                return
            }
            let frameCount = AVAudioFrameCount(floatSamples.count)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: self.sourceFormat, frameCapacity: frameCount),
                  let channelData = buffer.floatChannelData else {
                self.decrementPendingBuffer(expectedGeneration: generation)
                return
            }
            buffer.frameLength = frameCount
            let count = floatSamples.count
            floatSamples.withUnsafeBufferPointer { src in
                guard let base = src.baseAddress else { return }
                channelData[0].update(from: base, count: count)
                channelData[1].update(from: base, count: count)
            }
            if !player.isPlaying {
                player.play()
            }
            player.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                self?.decrementPendingBuffer(expectedGeneration: generation)
            }
        }
        return true
    }

    public func drain(timeoutMs: Int, completion: @escaping @Sendable () -> Void) {
        stateLock.lock()
        if pendingBuffers <= 0 {
            stateLock.unlock()
            completion()
            return
        }

        // Supersede any earlier drain waiter cleanly
        let previousCompletion = pendingDrainCompletion
        pendingDrainTimeout?.cancel()

        let clampedTimeoutMs = max(50, timeoutMs)
        let timeoutWork = DispatchWorkItem { [weak self] in
            self?.finishDrainIfPending()
        }
        pendingDrainCompletion = completion
        pendingDrainTimeout = timeoutWork
        stateLock.unlock()

        previousCompletion?()
        audioQueue.asyncAfter(deadline: .now() + .milliseconds(clampedTimeoutMs), execute: timeoutWork)
    }

    public func flushAndStop() {
        let orphanedCompletion: (@Sendable () -> Void)?
        stateLock.lock()
        playbackGeneration &+= 1
        pendingBuffers = 0
        pendingDrainTimeout?.cancel()
        pendingDrainTimeout = nil
        orphanedCompletion = pendingDrainCompletion
        pendingDrainCompletion = nil
        stateLock.unlock()

        orphanedCompletion?()

        audioQueue.async { [weak self] in
            self?.teardownGraphLocked()
        }
    }

    // MARK: - Internal (`audioQueue` only)

    private func prepareLocked(targetDeviceUID: String) -> Bool {
        if !needsReconfigure,
           let existingEngine = engine,
           let existingPlayer = player,
           existingEngine.isRunning,
           currentDeviceUID == targetDeviceUID {
            if !existingPlayer.isPlaying {
                existingPlayer.play()
            }
            return true
        }

        teardownGraphLocked()

        guard let deviceID = CoreAudioInputDeviceManager.deviceID(forUID: targetDeviceUID) else {
            return false
        }
        guard CoreAudioInputDeviceManager.channelCount(deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput) > 0 else {
            return false
        }

        CoreAudioInputDeviceManager.ensureOutputAudible(deviceID: deviceID)

        let newEngine = AVAudioEngine()
        let newPlayer = AVAudioPlayerNode()
        newEngine.attach(newPlayer)
        newEngine.connect(newPlayer, to: newEngine.mainMixerNode, format: sourceFormat)

        guard let outputUnit = newEngine.outputNode.audioUnit else {
            return false
        }
        var mutableDeviceID = deviceID
        let status = AudioUnitSetProperty(
            outputUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &mutableDeviceID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        guard status == noErr else {
            return false
        }

        do {
            newEngine.prepare()
            try newEngine.start()
            newPlayer.play()
        } catch {
            newPlayer.stop()
            newEngine.stop()
            return false
        }

        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: newEngine,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.audioQueue.async { [weak self] in
                self?.needsReconfigure = true
            }
        }

        engine = newEngine
        player = newPlayer
        configChangeObserver = observer
        needsReconfigure = false

        stateLock.lock()
        currentDeviceUID = targetDeviceUID
        stateLock.unlock()
        return true
    }

    private func teardownGraphLocked() {
        if let observer = configChangeObserver {
            NotificationCenter.default.removeObserver(observer)
            configChangeObserver = nil
        }
        player?.stop()
        player?.reset()
        engine?.stop()
        engine?.reset()
        player = nil
        engine = nil
        needsReconfigure = false

        stateLock.lock()
        currentDeviceUID = nil
        stateLock.unlock()
    }

    private func decrementPendingBuffer(expectedGeneration: UInt64) {
        var completionToCall: (@Sendable () -> Void)?
        stateLock.lock()
        if playbackGeneration == expectedGeneration {
            pendingBuffers = max(0, pendingBuffers - 1)
            if pendingBuffers == 0, let completion = pendingDrainCompletion {
                pendingDrainCompletion = nil
                pendingDrainTimeout?.cancel()
                pendingDrainTimeout = nil
                completionToCall = completion
            }
        }
        stateLock.unlock()
        completionToCall?()
    }

    private func finishDrainIfPending() {
        stateLock.lock()
        let completion = pendingDrainCompletion
        pendingDrainCompletion = nil
        pendingDrainTimeout = nil
        stateLock.unlock()
        completion?()
    }
}
