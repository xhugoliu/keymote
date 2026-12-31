import Foundation
import Testing
@testable import KeymoteCore

@Suite("ATVV 协议解码与语音麦源路由")
struct ATVVAndVoiceSourceTests {
    @Test("ATVV GET_CAPS 响应解析：验证 RC003 实机 16 kHz / 120B 帧与 8 kHz 拒绝")
    func atvvCapabilitiesParsing() {
        // Real RC003 payload documented in docs/hardware-dossier.md
        let rc003Caps = Data([0x0B, 0x01, 0x00, 0x00, 0x03, 0x00, 0x78, 0x00, 0x00])
        let parsed = ATVVCapabilities.parse(rc003Caps)
        #expect(parsed != nil)
        #expect(parsed?.version == 0x0100)
        #expect(parsed?.frameSize == 120)
        #expect(parsed?.sampleRate == 16_000)
        #expect(parsed?.supports16kHz == true)

        // 8 kHz only device must report supports16kHz == false
        let only8k = Data([0x0B, 0x01, 0x00, 0x01, 0x03, 0x00, 0x78, 0x00, 0x00])
        let parsed8k = ATVVCapabilities.parse(only8k)
        #expect(parsed8k?.sampleRate == 8_000)
        #expect(parsed8k?.supports16kHz == false)

        // Invalid opcode rejected
        #expect(ATVVCapabilities.parse(Data([0x04, 0x03, 0x02, 0x01])) == nil)
    }

    @Test("ATVV 控制报文解析（AUDIO_START / AUDIO_SYNC / AUDIO_STOP / CAPS）")
    func atvvControlEventParsing() {
        let start = ATVVControlEvent.parse(Data([0x04, 0x03, 0x02, 0x2A]))
        #expect(start == .audioStart(interaction: 0x03, codec: 0x02, sessionID: 0x2A))

        let sync = ATVVControlEvent.parse(Data([0x0A, 0x00, 0x05, 0xFF, 0xF0, 0x0C]))
        #expect(sync == .audioSync(frameNumber: 5, predictor: -16, stepIndex: 12))

        let stop = ATVVControlEvent.parse(Data([0x00, 0x02]))
        #expect(stop == .audioStop(reason: 0x02))
    }

    @Test("BLE ATT 20 字节分包重组为精确 120 字节 ATVV 音频帧并支持尾部冲刷")
    func frameAccumulatorReassemblesChunks() {
        var acc = ATVVFrameAccumulator(frameSize: 120)
        var emitted: [Data] = []
        // Feed 13 packets of 20 bytes = 260 bytes -> 2 full 120B frames + 20B remainder
        for i in 0..<13 {
            let chunk = Data(repeating: UInt8(i & 0xFF), count: 20)
            emitted.append(contentsOf: acc.append(chunk))
        }
        #expect(emitted.count == 2)
        #expect(emitted[0].count == 120)
        #expect(emitted[1].count == 120)

        let tail = acc.flushRemainder()
        #expect(tail?.count == 20)
        #expect(acc.flushRemainder() == nil)
    }

    @Test("IMA-ADPCM 高半字节优先解码、跨帧连续状态、AUDIO_SYNC 重置与 PCM 后处理限幅")
    func imaADPCMAndPostProcessing() {
        var decoder = IMAADPCMDecoder(lowNibbleFirst: false)
        // Byte 0x19: high nibble 0x1 (+step/8 + step/4), low nibble 0x9 (-step/8 - step/4)
        let samples = decoder.decode(Data([0x19, 0x2A, 0x3B]))
        #expect(samples.count == 6)
        #expect(decoder.stepIndex >= 0 && decoder.stepIndex <= 88)

        // Reset restores exact predictor/stepIndex with clamping
        decoder.reset(predictor: 40_000, stepIndex: 99)
        #expect(decoder.predictor == 32_767)
        #expect(decoder.stepIndex == 88)

        // Post-processor suppresses single-sample spike and clamps gain to [-1, 1]
        var post = ATVVPCMPostProcessor()
        let rawWithSpike: [Int16] = [100, 100, 28_000, 100, 100, 100]
        let processed = post.processToFloat32(rawWithSpike, gainPercent: 200)
        #expect(processed.count == rawWithSpike.count)
        for sample in processed {
            #expect(sample >= -1.0 && sample <= 1.0)
        }
        // Spike at index 2 should be significantly attenuated compared to raw ~0.85 * 2.0
        #expect(abs(processed[3]) < 0.6)
    }

    @Test("RC003 BLE 电池 2A19 与 BAS v1.1 2BED 充电状态解码")
    func rc003BatteryDecoding() {
        #expect(RC003BatteryDecoder.decodeLevel(Data([87])) == 87)
        #expect(RC003BatteryDecoder.decodeLevel(Data([120])) == 100)
        #expect(RC003BatteryDecoder.decodeLevel(Data()) == nil)

        // Byte 0 flags, Bytes 1-2 power state: chargeState (bits 6..7) = 1 (charging), wired (bits 2..3) = 1
        let chargingBits: UInt16 = (1 << 2) | (1 << 6)
        let chargingData = Data([0x00, UInt8(chargingBits & 0xFF), UInt8(chargingBits >> 8)])
        #expect(RC003BatteryDecoder.decodePowerState(chargingData) == .charging)

        // Discharging on battery: chargeState = 2
        let batteryBits: UInt16 = (2 << 6)
        let batteryData = Data([0x00, UInt8(batteryBits & 0xFF), UInt8(batteryBits >> 8)])
        #expect(RC003BatteryDecoder.decodePowerState(batteryData) == .battery)

        let status = RC003BatteryStatus(levelPercent: 85, powerState: .charging)
        #expect(status.compactLabel == "85% ⚡")
    }

    @Test("多麦源解析、KeymoteMic 优先级、断连回退与循环切换")
    func voiceMicSourceResolutionAndCycling() throws {
        let glasses = AudioInputDeviceInfo(
            uid: "bt-glasses-uid",
            name: "Mijia Audio Glasses 2",
            transport: .bluetooth,
            inputChannelCount: 1,
            outputChannelCount: 0,
            sampleRate: 16_000,
            isDefaultInput: true
        )
        let usbMic = AudioInputDeviceInfo(
            uid: "usb-mic-uid",
            name: "Studio USB Mic",
            transport: .usb,
            inputChannelCount: 2,
            outputChannelCount: 0,
            sampleRate: 48_000,
            isDefaultInput: false
        )
        let legacyLoopback = AudioInputDeviceInfo(
            uid: "BlackHole2ch_UID",
            name: "BlackHole 2ch",
            transport: .usb,
            inputChannelCount: 2,
            outputChannelCount: 2,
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

        // KeymoteMic always wins over fallback loopback drivers when both exist
        let preferred = VirtualMicDriverSpec.selectLoopbackDevice(from: [glasses, legacyLoopback, keymoteMic])
        #expect(preferred == keymoteMic)

        // Falls back to existing compatible loopback when KeymoteMic is absent
        let fallbackLoopback = VirtualMicDriverSpec.selectLoopbackDevice(from: [glasses, legacyLoopback])
        #expect(fallbackLoopback == legacyLoopback)

        // Physical input list excludes known loopback virtual mics AND CoreAudio internal auto-aggregates
        let privateAggregate = AudioInputDeviceInfo(
            uid: "CADefaultDeviceAggregate-92272-0",
            name: "CADefaultDeviceAggregate-92272-0",
            transport: .aggregate,
            inputChannelCount: 1,
            outputChannelCount: 2,
            sampleRate: 48_000
        )
        let physicals = VoiceMicSourceResolver.physicalInputs(
            from: [glasses, usbMic, legacyLoopback, keymoteMic, privateAggregate],
            activeVirtualMic: keymoteMic
        )
        #expect(physicals.map(\.uid) == ["bt-glasses-uid", "usb-mic-uid"])

        let snap = VoiceSessionSnapshot(availableInputs: [glasses, keymoteMic], activeVirtualMic: keymoteMic)
        L10n.withLanguage(.zhHans) {
            #expect(snap.formattedSourceLabel(.systemDefault) == "跟随系统（Mijia Audio Glasses 2）")
            #expect(snap.formattedSourceLabel(.remoteMic) == "遥控器麦")
        }
        L10n.withLanguage(.en) {
            #expect(snap.formattedSourceLabel(.systemDefault) == "System (Mijia Audio Glasses 2)")
            #expect(snap.formattedSourceLabel(.remoteMic) == "Remote Mic")
        }

        // Remote mic resolves when virtual mic + BLE ready; falls back cleanly when BLE not ready
        let ready = VoiceMicSourceResolver.resolve(
            config: VoiceMicConfig(selectedSource: .remoteMic),
            availableInputs: [glasses, keymoteMic],
            activeVirtualMic: keymoteMic,
            bleReady: true
        )
        #expect(ready == .remoteMic(virtualDevice: keymoteMic))

        L10n.withLanguage(.zhHans) {
            let bleOfflineFallback = VoiceMicSourceResolver.resolve(
                config: VoiceMicConfig(selectedSource: .remoteMic, fallbackToSystemWhenUnavailable: true),
                availableInputs: [glasses, keymoteMic],
                activeVirtualMic: keymoteMic,
                bleReady: false
            )
            #expect(bleOfflineFallback == .systemDefault(fallbackReason: "遥控器 BLE 音频未就绪 · 已回退系统麦"))

            let bleOfflineStrict = VoiceMicSourceResolver.resolve(
                config: VoiceMicConfig(selectedSource: .remoteMic, fallbackToSystemWhenUnavailable: false),
                availableInputs: [glasses, keymoteMic],
                activeVirtualMic: keymoteMic,
                bleReady: false
            )
            #expect(bleOfflineStrict == .unavailable(reason: "遥控器 BLE 音频未就绪"))
        }

        L10n.withLanguage(.en) {
            let bleOfflineFallbackEn = VoiceMicSourceResolver.resolve(
                config: VoiceMicConfig(selectedSource: .remoteMic, fallbackToSystemWhenUnavailable: true),
                availableInputs: [glasses, keymoteMic],
                activeVirtualMic: keymoteMic,
                bleReady: false
            )
            #expect(bleOfflineFallbackEn == .systemDefault(fallbackReason: "Remote BLE audio not ready · Using System Mic"))

            let bleOfflineStrictEn = VoiceMicSourceResolver.resolve(
                config: VoiceMicConfig(selectedSource: .remoteMic, fallbackToSystemWhenUnavailable: false),
                availableInputs: [glasses, keymoteMic],
                activeVirtualMic: keymoteMic,
                bleReady: false
            )
            #expect(bleOfflineStrictEn == .unavailable(reason: "Remote BLE audio not ready"))
        }

        // Cycle order with 2+ physical mics: systemDefault -> remoteMic -> glasses -> usbMic -> systemDefault
        let allDevices = [glasses, usbMic, keymoteMic]
        let c1 = VoiceMicSourceResolver.nextCycledSource(current: .systemDefault, availableInputs: allDevices, activeVirtualMic: keymoteMic)
        #expect(c1 == .remoteMic)
        let c2 = VoiceMicSourceResolver.nextCycledSource(current: c1, availableInputs: allDevices, activeVirtualMic: keymoteMic)
        #expect(c2 == .audioDevice(uid: "bt-glasses-uid", name: "Mijia Audio Glasses 2"))
        let c3 = VoiceMicSourceResolver.nextCycledSource(current: c2, availableInputs: allDevices, activeVirtualMic: keymoteMic)
        #expect(c3 == .audioDevice(uid: "usb-mic-uid", name: "Studio USB Mic"))
        let c4 = VoiceMicSourceResolver.nextCycledSource(current: c3, availableInputs: allDevices, activeVirtualMic: keymoteMic)
        #expect(c4 == .systemDefault)

        // Single physical mic that is already system default deduplicates cleanly into 2-way toggle (systemDefault <-> remoteMic)
        let soleDefaultDevices = [glasses, keymoteMic]
        let s1 = VoiceMicSourceResolver.nextCycledSource(current: .systemDefault, availableInputs: soleDefaultDevices, activeVirtualMic: keymoteMic)
        #expect(s1 == .remoteMic)
        let s2 = VoiceMicSourceResolver.nextCycledSource(current: s1, availableInputs: soleDefaultDevices, activeVirtualMic: keymoteMic)
        #expect(s2 == .systemDefault)
        // Explicitly selected sole default physical device jumps straight to remoteMic instead of no-op
        let s3 = VoiceMicSourceResolver.nextCycledSource(
            current: .audioDevice(uid: "bt-glasses-uid", name: "Mijia Audio Glasses 2"),
            availableInputs: soleDefaultDevices,
            activeVirtualMic: keymoteMic
        )
        #expect(s3 == .remoteMic)

        // Codable round-trip for VoiceMicConfig
        let cfg = VoiceMicConfig(
            selectedSource: .audioDevice(uid: "usb-mic-uid", name: "Studio USB Mic"),
            routingMode: .virtualMicOnly,
            fallbackToSystemWhenUnavailable: false,
            remoteMicGainPercent: 175
        )
        let encoded = try JSONEncoder().encode(cfg)
        let decoded = try JSONDecoder().decode(VoiceMicConfig.self, from: encoded)
        #expect(decoded == cfg)
    }
}
