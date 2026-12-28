import Foundation

/// Google ATVV v1.0 & BLE Battery Service protocol constants, parsers, and pure IMA/DVI ADPCM audio decoder
/// for Xiaomi Bluetooth Remote 2 Pro (`RC003`, FW `2671`).
///
/// Verified ground truth (see `docs/hardware-dossier.md`):
/// - ATVV Service `AB5E0001-...`: Transmit `0002`, Audio `0003`, Control `0004`
/// - `GET_CAPS` v1.0 (`0A 01 00 00 03 03`) -> `CAPS_RESP` (`0B ...`), 16 kHz, 120-byte headerless frames (240 samples = 15 ms)
/// - 4-bit IMA/DVI ADPCM, high-nibble-first, continuous `predictor` / `stepIndex` across frames
/// - HTT-only physical hold streaming (~60s firmware cap); `MIC_OPEN` yields no audio frames
public enum ATVVProtocol {
    public static let serviceUUID = "AB5E0001-5A21-4F05-BC7D-AF01F617B664"
    public static let transmitUUID = "AB5E0002-5A21-4F05-BC7D-AF01F617B664"
    public static let audioUUID = "AB5E0003-5A21-4F05-BC7D-AF01F617B664"
    public static let controlUUID = "AB5E0004-5A21-4F05-BC7D-AF01F617B664"

    public static let deviceInformationServiceUUID = "180A"
    public static let modelNumberCharacteristicUUID = "2A24"
    public static let batteryServiceUUID = "180F"
    public static let batteryLevelCharacteristicUUID = "2A19"
    public static let batteryLevelStatusCharacteristicUUID = "2BED"

    /// Accepted peripheral names for Xiaomi RC001 / RC003 discovery matching.
    public static let knownRemoteNames: Set<String> = [
        "小米蓝牙语音遥控器",
        "mi rc",
        "xiaomi bluetooth remote 2 pro",
    ]

    public static let expectedSampleRate: Double = 16_000
    public static let defaultFrameSizeBytes: Int = 120
    public static let firmwareSessionCapSeconds: Int = 60

    /// `GET_CAPS` v1.0 command requesting 8 kHz + 16 kHz codec capability info.
    public static let getCapabilitiesV10 = Data([0x0A, 0x01, 0x00, 0x00, 0x03, 0x03])

    public static func matchesKnownRemoteName(_ name: String?) -> Bool {
        guard let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return false
        }
        return knownRemoteNames.contains(trimmed.lowercased())
    }
}

/// Parsed response to ATVV `GET_CAPS` (`0x0B`).
public struct ATVVCapabilities: Equatable, Hashable, Sendable {
    public let version: UInt16
    public let codecs: UInt8
    public let interaction: UInt8
    public let frameSize: Int
    public let selectedCodec: UInt8
    public let sampleRate: Double

    public init(
        version: UInt16 = 0x0100,
        codecs: UInt8 = 0x02,
        interaction: UInt8 = 0x03,
        frameSize: Int = ATVVProtocol.defaultFrameSizeBytes,
        selectedCodec: UInt8 = 0x02,
        sampleRate: Double = ATVVProtocol.expectedSampleRate
    ) {
        self.version = version
        self.codecs = codecs
        self.interaction = interaction
        self.frameSize = frameSize
        self.selectedCodec = selectedCodec
        self.sampleRate = sampleRate
    }

    public var supports16kHz: Bool {
        sampleRate == ATVVProtocol.expectedSampleRate
    }

    public static func parse(_ data: Data) -> ATVVCapabilities? {
        let bytes = Array(data)
        guard bytes.count >= 7, bytes[0] == 0x0B else { return nil }

        let version = (UInt16(bytes[1]) << 8) | UInt16(bytes[2])
        var codecs: UInt8
        var interaction: UInt8

        if version >= 0x0100 {
            codecs = bytes[3]
            interaction = bytes[4]
            // RC003 (`0B 01 00 00 03 00 78 00 00`) places codec flags at byte 4 when byte 3 is 0x00.
            if codecs == 0, bytes.count >= 9, (bytes[4] & 0x03) != 0 {
                codecs = bytes[4]
                interaction = 0x03
            }
        } else {
            guard bytes.count >= 9 else { return nil }
            codecs = bytes[4]
            interaction = 0
        }

        let rawFrameSize = (Int(bytes[5]) << 8) | Int(bytes[6])
        let frameSize = rawFrameSize > 0 ? rawFrameSize : ATVVProtocol.defaultFrameSizeBytes
        let selectedCodec: UInt8 = (codecs & 0x02) != 0 ? 0x02 : 0x01
        let sampleRate: Double = selectedCodec == 0x02 ? 16_000 : 8_000

        return ATVVCapabilities(
            version: version,
            codecs: codecs,
            interaction: interaction,
            frameSize: frameSize,
            selectedCodec: selectedCodec,
            sampleRate: sampleRate
        )
    }
}

/// Decoded event from the ATVV Control characteristic (`AB5E0004`).
public enum ATVVControlEvent: Equatable, Hashable, Sendable {
    case audioStop(reason: UInt8)
    case audioStart(interaction: UInt8, codec: UInt8, sessionID: UInt8)
    case audioSync(frameNumber: UInt16, predictor: Int16, stepIndex: UInt8)
    case capabilities(ATVVCapabilities)
    case unknown(Data)

    public static func parse(_ data: Data) -> ATVVControlEvent {
        let bytes = Array(data)
        guard let opcode = bytes.first else { return .unknown(data) }

        switch opcode {
        case 0x00:
            let reason: UInt8 = bytes.count >= 2 ? bytes[1] : 0
            return .audioStop(reason: reason)

        case 0x04:
            guard bytes.count >= 4 else { return .unknown(data) }
            return .audioStart(interaction: bytes[1], codec: bytes[2], sessionID: bytes[3])

        case 0x0A:
            // ATVV AUDIO_SYNC: [0x0A, frameHi, frameLo, predHi, predLo, stepIndex]
            guard bytes.count >= 6 else { return .unknown(data) }
            let frameNumber = (UInt16(bytes[1]) << 8) | UInt16(bytes[2])
            let predUnsigned = (UInt16(bytes[3]) << 8) | UInt16(bytes[4])
            let predictor = Int16(bitPattern: predUnsigned)
            let stepIndex = bytes[5]
            return .audioSync(frameNumber: frameNumber, predictor: predictor, stepIndex: stepIndex)

        case 0x0B:
            if let caps = ATVVCapabilities.parse(data) {
                return .capabilities(caps)
            }
            return .unknown(data)

        default:
            return .unknown(data)
        }
    }
}

/// Decodes BLE Battery Service (`0x180F`) `2A19` and BAS v1.1 `2BED` payloads.
public enum RC003BatteryDecoder {
    public static func decodeLevel(_ data: Data) -> Int? {
        guard let raw = data.first else { return nil }
        return min(100, Int(raw))
    }

    /// BAS v1.1 `2BED` Battery Level Status:
    /// - Byte 0: Flags
    /// - Bytes 1–2: Power State bitfield (little-endian UInt16):
    ///   - bits 2..3: Wired External Power Source Connected (0=No, 1=Yes)
    ///   - bits 4..5: Wireless External Power Source Connected (0=No, 1=Yes)
    ///   - bits 6..7: Battery Charge State (1=Charging, 2=Discharging Active, 3=Discharging Inactive)
    public static func decodePowerState(_ data: Data) -> RC003PowerState {
        let bytes = Array(data)
        guard bytes.count >= 3 else { return .unknown }
        let powerStateBits = UInt16(bytes[1]) | (UInt16(bytes[2]) << 8)
        let wiredConnected = ((powerStateBits >> 2) & 0x03) == 1
        let wirelessConnected = ((powerStateBits >> 4) & 0x03) == 1
        let chargeState = (powerStateBits >> 6) & 0x03

        if chargeState == 1 {
            return .charging
        }
        if wiredConnected || wirelessConnected {
            return .externalPowerNotCharging
        }
        if chargeState == 2 || chargeState == 3 {
            return .battery
        }
        return .unknown
    }
}

/// Reassembles incoming BLE ATT chunks on `AB5E0003` into exact `frameSize`-byte ATVV audio frames.
public struct ATVVFrameAccumulator: Sendable {
    public private(set) var frameSize: Int
    private var buffer = Data()

    public init(frameSize: Int = ATVVProtocol.defaultFrameSizeBytes) {
        self.frameSize = max(1, frameSize)
    }

    public mutating func reset(frameSize: Int? = nil) {
        if let frameSize {
            self.frameSize = max(1, frameSize)
        }
        buffer.removeAll(keepingCapacity: true)
    }

    public mutating func append(_ chunk: Data) -> [Data] {
        guard !chunk.isEmpty else { return [] }
        buffer.append(chunk)
        var frames: [Data] = []
        while buffer.count >= frameSize {
            frames.append(Data(buffer.prefix(frameSize)))
            buffer.removeFirst(frameSize)
        }
        return frames
    }

    /// Flushes any partial trailing bytes at stream stop so short tail fragments aren't silently lost.
    public mutating func flushRemainder() -> Data? {
        guard !buffer.isEmpty else { return nil }
        let remainder = buffer
        buffer.removeAll(keepingCapacity: true)
        return remainder
    }
}

/// Pure Swift 4-bit IMA/DVI ADPCM decoder for ATVV headerless audio frames.
public struct IMAADPCMDecoder: Sendable {
    private static let stepTable: [Int] = [
        7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31,
        34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130,
        143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449,
        494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411,
        1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026,
        4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442,
        11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623,
        27086, 29794, 32767,
    ]
    private static let indexTable: [Int] = [-1, -1, -1, -1, 2, 4, 6, 8]

    public private(set) var predictor: Int = 0
    public private(set) var stepIndex: Int = 0
    public var lowNibbleFirst: Bool

    public init(lowNibbleFirst: Bool = false) {
        self.lowNibbleFirst = lowNibbleFirst
    }

    public mutating func reset(predictor: Int = 0, stepIndex: Int = 0) {
        self.predictor = min(32_767, max(-32_768, predictor))
        self.stepIndex = min(88, max(0, stepIndex))
    }

    public mutating func decode(_ data: Data) -> [Int16] {
        guard !data.isEmpty else { return [] }
        var output: [Int16] = []
        output.reserveCapacity(data.count * 2)

        for byte in data {
            let first = lowNibbleFirst ? (byte & 0x0F) : ((byte >> 4) & 0x0F)
            let second = lowNibbleFirst ? ((byte >> 4) & 0x0F) : (byte & 0x0F)
            output.append(decodeNibble(first))
            output.append(decodeNibble(second))
        }
        return output
    }

    private mutating func decodeNibble(_ nibble: UInt8) -> Int16 {
        let step = Self.stepTable[stepIndex]
        var diff = step >> 3
        if (nibble & 0x01) != 0 { diff += step >> 2 }
        if (nibble & 0x02) != 0 { diff += step >> 1 }
        if (nibble & 0x04) != 0 { diff += step }

        if (nibble & 0x08) != 0 {
            predictor -= diff
        } else {
            predictor += diff
        }
        if predictor > 32_767 { predictor = 32_767 }
        if predictor < -32_768 { predictor = -32_768 }

        stepIndex += Self.indexTable[Int(nibble & 0x07)]
        if stepIndex < 0 { stepIndex = 0 }
        if stepIndex > 88 { stepIndex = 88 }

        return Int16(predictor)
    }
}

/// Stateful PCM post-processor: single-sample spike suppression + `[0.25, 0.5, 0.25]` 3-tap low-pass
/// + gain scaling and `[-1.0, 1.0]` hard safety limiting across consecutive ATVV frames.
public struct ATVVPCMPostProcessor: Sendable {
    private var prev2: Float = 0
    private var prev1: Float = 0
    private var hasHistory: Bool = false

    public init() {}

    public mutating func reset() {
        prev2 = 0
        prev1 = 0
        hasHistory = false
    }

    public mutating func processToFloat32(_ samples: [Int16], gainPercent: Int = 100) -> [Float] {
        guard !samples.isEmpty else { return [] }
        let clampedGain = Float(min(400, max(50, gainPercent))) / 100.0
        let invScale: Float = 1.0 / Float(Int16.max)

        var output: [Float] = []
        output.reserveCapacity(samples.count)

        for rawSample in samples {
            let x = Float(rawSample) * invScale
            if !hasHistory {
                prev2 = x
                prev1 = x
                hasHistory = true
                let scaled = max(-1.0, min(1.0, x * clampedGain))
                output.append(scaled)
                continue
            }

            // Single-sample impulse spike suppression: clamp isolated glitches far from both neighbors
            let neighborAvg = 0.5 * (prev2 + x)
            let devPrev1 = abs(prev1 - neighborAvg)
            let neighborSpread = abs(x - prev2)
            let despikedPrev1: Float
            if devPrev1 > 0.35 && devPrev1 > (neighborSpread * 2.5 + 0.08) {
                despikedPrev1 = neighborAvg
            } else {
                despikedPrev1 = prev1
            }

            // 3-tap [0.25, 0.5, 0.25] gentle low-pass filter to reduce ADPCM quantization hiss
            let smoothed = 0.25 * prev2 + 0.5 * despikedPrev1 + 0.25 * x
            prev2 = despikedPrev1
            prev1 = x

            let scaled = max(-1.0, min(1.0, smoothed * clampedGain))
            output.append(scaled)
        }

        return output
    }
}
