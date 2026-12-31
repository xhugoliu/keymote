import Foundation
import Testing
@testable import KeymoteCore
@testable import KeymoteMac

private final class MockAudioRouter: AudioInputRouting, @unchecked Sendable {
    private let lock = NSLock()
    var devices: [AudioInputDeviceInfo]
    var currentDefaultUID: String?
    var setCalls: [String] = []
    var driverOnDisk: Bool = true

    init(devices: [AudioInputDeviceInfo], defaultUID: String?) {
        self.devices = devices
        self.currentDefaultUID = defaultUID
    }

    func listDevices() -> [AudioInputDeviceInfo] {
        lock.lock()
        defer { lock.unlock() }
        return devices.map { dev in
            AudioInputDeviceInfo(
                uid: dev.uid,
                name: dev.name,
                transport: dev.transport,
                inputChannelCount: dev.inputChannelCount,
                outputChannelCount: dev.outputChannelCount,
                sampleRate: dev.sampleRate,
                isDefaultInput: dev.uid == currentDefaultUID
            )
        }
    }

    func defaultInputDeviceUID() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return currentDefaultUID
    }

    @discardableResult
    func setDefaultInputDevice(uid: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard devices.contains(where: { $0.uid == uid && $0.inputChannelCount > 0 }) else { return false }
        currentDefaultUID = uid
        setCalls.append(uid)
        return true
    }

    func isKeymoteDriverInstalledOnDisk() -> Bool { driverOnDisk }
    func startObservingChanges(_ handler: @escaping @Sendable () -> Void) {}
    func stopObservingChanges() {}
}

private final class MockVirtualMicOutput: VirtualMicOutputSink, @unchecked Sendable {
    private let lock = NSLock()
    private var _boundUID: String?
    var preparedUIDs: [String] = []
    var enqueuedSamples: [[Float]] = []
    var drainCount: Int = 0
    var flushCount: Int = 0
    var prepareShouldSucceed: Bool = true

    var boundDeviceUID: String? {
        lock.lock()
        defer { lock.unlock() }
        return _boundUID
    }

    @discardableResult
    func prepare(targetDeviceUID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        preparedUIDs.append(targetDeviceUID)
        if prepareShouldSucceed {
            _boundUID = targetDeviceUID
            return true
        }
        return false
    }

    @discardableResult
    func enqueue(floatSamples: [Float]) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        enqueuedSamples.append(floatSamples)
        return true
    }

    func drain(timeoutMs: Int, completion: @escaping @Sendable () -> Void) {
        lock.lock()
        drainCount += 1
        lock.unlock()
        completion()
    }

    func flushAndStop() {
        lock.lock()
        flushCount += 1
        lock.unlock()
    }
}

private final class MockBLEAudioSource: BLEAudioSource, @unchecked Sendable {
    var onStateChanged: (@Sendable (BLEAudioConnectionState) -> Void)?
    var onBatteryChanged: (@Sendable (RC003BatteryStatus) -> Void)?
    var onStreamStarted: (@Sendable (UInt8) -> Void)?
    var onAudioFrame: (@Sendable ([Float]) -> Void)?
    var onStreamStopped: (@Sendable (UInt8) -> Void)?

    private let lock = NSLock()
    var startedWithPromptCount: Int = 0
    var lastGainPercent: Int = 100

    func setGainPercent(_ percent: Int) {
        lock.lock()
        lastGainPercent = percent
        lock.unlock()
    }

    func startIfAuthorized() {}

    func start(requestPermissionIfNeeded: Bool) {
        lock.lock()
        if requestPermissionIfNeeded { startedWithPromptCount += 1 }
        lock.unlock()
    }

    func pokeReconnectIfActive() {}
    func stop() {}
}

private final class MockVoiceSynthesizer: VoiceChordSynthesizing, @unchecked Sendable {
    private let lock = NSLock()
    var events: [String] = []

    func tapVoiceChord(_ chord: KeyChord, tapCount: Int) {
        lock.lock()
        let suffix = tapCount > 1 ? "*\(tapCount)" : ""
        events.append("tap:\(chord.displayLabel)\(suffix)")
        lock.unlock()
    }

    func beginVoiceHoldChord(_ chord: KeyChord) {
        lock.lock()
        events.append("beginHold:\(chord.displayLabel)")
        lock.unlock()
    }

    func endVoiceHoldChord(_ chord: KeyChord) {
        lock.lock()
        events.append("endHold:\(chord.displayLabel)")
        lock.unlock()
    }
}

@Suite("VoiceSessionCoordinator 多麦源路由与 ATVV 语音会话")
struct VoiceSessionCoordinatorTests {
    private func makeFixture(config: VoiceMicConfig = VoiceMicConfig()) -> (
        coordinator: VoiceSessionCoordinator,
        router: MockAudioRouter,
        vmic: MockVirtualMicOutput,
        ble: MockBLEAudioSource,
        synth: MockVoiceSynthesizer
    ) {
        let glasses = AudioInputDeviceInfo(
            uid: "glasses-uid",
            name: "Mijia Audio Glasses 2",
            transport: .bluetooth,
            inputChannelCount: 1,
            outputChannelCount: 0,
            sampleRate: 16_000,
            isDefaultInput: true
        )
        let usbMic = AudioInputDeviceInfo(
            uid: "usb-uid",
            name: "Desk USB Mic",
            transport: .usb,
            inputChannelCount: 2,
            outputChannelCount: 0,
            sampleRate: 48_000
        )
        let keymoteMic = AudioInputDeviceInfo(
            uid: VirtualMicDriverSpec.deviceUID,
            name: VirtualMicDriverSpec.deviceName,
            transport: .usb,
            inputChannelCount: 2,
            outputChannelCount: 2,
            sampleRate: 48_000
        )
        let router = MockAudioRouter(devices: [glasses, usbMic, keymoteMic], defaultUID: "glasses-uid")
        let vmic = MockVirtualMicOutput()
        let ble = MockBLEAudioSource()
        let synth = MockVoiceSynthesizer()

        let suiteName = "keymote.test.voice.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let coord = VoiceSessionCoordinator(
            audioRouter: router,
            virtualMic: vmic,
            bleSource: ble,
            defaults: defaults,
            initialConfig: config
        )
        coord.setChordSynthesizer(synth)
        coord.start()
        coord.flushForTesting()
        return (coord, router, vmic, ble, synth)
    }

    @Test("物理麦会话级临时切麦：点按开关与按住说话均切入目标麦并在结束后自动恢复原默认麦")
    func scopedSwitchForPhysicalMicToggleAndPTT() {
        let cfg = VoiceMicConfig(
            selectedSource: .audioDevice(uid: "usb-uid", name: "Desk USB Mic"),
            routingMode: .scopedDefaultSwitch,
            commitGraceMs: 0
        )
        let (coord, router, _, _, synth) = makeFixture(config: cfg)

        // Odd toggle tap -> switches default input to usb-uid & taps toggle chord (with tapCount=2)
        coord.handleVoiceToggle(
            chord: DefaultKeymap.defaultVoiceToggleChord,
            tapCount: DefaultKeymap.defaultVoiceToggleTapCount
        )
        coord.flushForTesting()
        #expect(router.currentDefaultUID == "usb-uid")
        #expect(coord.currentSnapshot.isToggleSessionActive == true)
        #expect(synth.events == ["tap:\(DefaultKeymap.defaultVoiceToggleChord.displayLabel)*2"])

        // Even toggle tap -> taps toggle chord & restores glasses-uid
        coord.handleVoiceToggle(
            chord: DefaultKeymap.defaultVoiceToggleChord,
            tapCount: DefaultKeymap.defaultVoiceToggleTapCount
        )
        coord.flushForTesting()
        #expect(router.currentDefaultUID == "glasses-uid")
        #expect(coord.currentSnapshot.isToggleSessionActive == false)

        // PTT hold -> switches to usb-uid, releases & restores glasses-uid
        coord.beginVoicePushToTalk(chord: DefaultKeymap.defaultVoicePushToTalkChord)
        coord.flushForTesting()
        #expect(router.currentDefaultUID == "usb-uid")
        #expect(synth.events.last == "beginHold:\(DefaultKeymap.defaultVoicePushToTalkChord.displayLabel)")

        coord.endVoicePushToTalk(chord: DefaultKeymap.defaultVoicePushToTalkChord)
        coord.flushForTesting()
        #expect(router.currentDefaultUID == "glasses-uid")
        #expect(synth.events.last == "endHold:\(DefaultKeymap.defaultVoicePushToTalkChord.displayLabel)")
    }

    @Test("遥控器麦强制 HTT 约束：短按不发开关热键并弹提示，长按冲刷 pre-roll、drain 排空并恢复原麦")
    func remoteMicEnforcesHTTPreRollDrainAndRestore() {
        let cfg = VoiceMicConfig(
            selectedSource: .remoteMic,
            routingMode: .scopedDefaultSwitch,
            commitGraceMs: 0,
            drainTimeoutMs: 100
        )
        let (coord, router, vmic, ble, synth) = makeFixture(config: cfg)

        // Bring BLE audio ready
        ble.onStateChanged?(.ready(sampleRate: 16_000, frameSize: 120))
        coord.flushForTesting()

        // 1. Short tap in remoteMic mode must NOT emit toggle chord (RC003 is HTT-only)
        coord.handleVoiceToggle(
            chord: DefaultKeymap.defaultVoiceToggleChord,
            tapCount: DefaultKeymap.defaultVoiceToggleTapCount
        )
        coord.flushForTesting()
        #expect(synth.events.isEmpty)
        #expect(coord.currentSnapshot.lastNotice == L10n.tr("voice.notice.remoteHoldToTalk"))
        #expect(coord.currentSnapshot.lastNoticeIsWarning == true)
        #expect(router.currentDefaultUID == "glasses-uid")

        // 2. Physical hold: BLE stream starts & delivers pre-roll BEFORE holdMs triggers beginVoicePushToTalk
        ble.onStreamStarted?(1)
        ble.onAudioFrame?([0.1, 0.2, 0.3])
        coord.flushForTesting()
        #expect(vmic.enqueuedSamples.isEmpty) // Held in pre-roll until PTT begins

        // Hold threshold reached -> prepares KeymoteMic, switches default input, starts PTT chord, flushes pre-roll
        coord.beginVoicePushToTalk(chord: DefaultKeymap.defaultVoicePushToTalkChord)
        coord.flushForTesting()
        #expect(router.currentDefaultUID == VirtualMicDriverSpec.deviceUID)
        #expect(vmic.boundDeviceUID == VirtualMicDriverSpec.deviceUID)
        #expect(vmic.enqueuedSamples == [[0.1, 0.2, 0.3]])
        #expect(synth.events == ["beginHold:\(DefaultKeymap.defaultVoicePushToTalkChord.displayLabel)"])

        // Live audio frame passes straight through
        ble.onAudioFrame?([0.4, 0.5])
        coord.flushForTesting()
        #expect(vmic.enqueuedSamples.count == 2)
        #expect(vmic.enqueuedSamples[1] == [0.4, 0.5])

        // Release Voice -> drains audio, releases PTT chord, restores glasses-uid
        coord.endVoicePushToTalk(chord: DefaultKeymap.defaultVoicePushToTalkChord)
        coord.flushForTesting()
        #expect(vmic.drainCount == 1)
        #expect(synth.events == [
            "beginHold:\(DefaultKeymap.defaultVoicePushToTalkChord.displayLabel)",
            "endHold:\(DefaultKeymap.defaultVoicePushToTalkChord.displayLabel)",
        ])
        #expect(router.currentDefaultUID == "glasses-uid")
    }

    @Test("仅驱动虚拟麦模式绝不修改系统默认输入；远端 60s 提前断流与断连急救必释放按键并恢复原麦")
    func virtualMicOnlyAndUnexpectedStreamStopAndEmergencyCleanup() {
        // A. virtualMicOnly never calls setDefaultInputDevice
        let cfgOnly = VoiceMicConfig(
            selectedSource: .remoteMic,
            routingMode: .virtualMicOnly,
            commitGraceMs: 0
        )
        let (coordOnly, routerOnly, vmicOnly, bleOnly, synthOnly) = makeFixture(config: cfgOnly)
        bleOnly.onStateChanged?(.ready(sampleRate: 16_000, frameSize: 120))
        coordOnly.flushForTesting()

        coordOnly.beginVoicePushToTalk(chord: DefaultKeymap.defaultVoicePushToTalkChord)
        coordOnly.flushForTesting()
        #expect(routerOnly.setCalls.isEmpty)
        #expect(vmicOnly.boundDeviceUID == VirtualMicDriverSpec.deviceUID)

        // Remote stops streaming unexpectedly (e.g. 60s firmware cap) while user still holding -> releases PTT cleanly
        bleOnly.onStreamStopped?(0x02)
        coordOnly.flushForTesting()
        #expect(coordOnly.currentSnapshot.isPushToTalkActive == false)
        #expect(synthOnly.events.last == "endHold:\(DefaultKeymap.defaultVoicePushToTalkChord.displayLabel)")

        // B. Emergency cleanup during scoped remote mic hold restores original system default immediately
        let cfgScoped = VoiceMicConfig(
            selectedSource: .remoteMic,
            routingMode: .scopedDefaultSwitch,
            commitGraceMs: 500
        )
        let (coordScoped, routerScoped, vmicScoped, bleScoped, synthScoped) = makeFixture(config: cfgScoped)
        bleScoped.onStateChanged?(.ready(sampleRate: 16_000, frameSize: 120))
        coordScoped.flushForTesting()

        coordScoped.beginVoicePushToTalk(chord: DefaultKeymap.defaultVoicePushToTalkChord)
        coordScoped.flushForTesting()
        #expect(routerScoped.currentDefaultUID == VirtualMicDriverSpec.deviceUID)

        coordScoped.emergencyCleanup()
        #expect(routerScoped.currentDefaultUID == "glasses-uid")
        #expect(vmicScoped.flushCount >= 1)
        #expect(synthScoped.events.last == "endHold:\(DefaultKeymap.defaultVoicePushToTalkChord.displayLabel)")
    }
}
