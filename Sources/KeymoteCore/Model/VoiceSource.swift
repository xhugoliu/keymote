import Foundation

/// Identifies the physical transport of a CoreAudio input/output device.
public enum AudioTransportKind: String, Codable, Equatable, Hashable, Sendable {
    case builtIn
    case usb
    case bluetooth
    case bluetoothLE
    case virtual
    case aggregate
    case hdmi
    case other

    public var shortLabel: String {
        switch self {
        case .builtIn: return "内置"
        case .usb: return "USB"
        case .bluetooth, .bluetoothLE: return "蓝牙"
        case .virtual: return "虚拟"
        case .aggregate: return "聚合"
        case .hdmi: return "HDMI"
        case .other: return "外接"
        }
    }
}

/// Snapshot metadata for a CoreAudio device visible on the host.
public struct AudioInputDeviceInfo: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String { uid }
    public let uid: String
    public let name: String
    public let transport: AudioTransportKind
    public let inputChannelCount: Int
    public let outputChannelCount: Int
    public let sampleRate: Double
    public let isDefaultInput: Bool

    public init(
        uid: String,
        name: String,
        transport: AudioTransportKind = .other,
        inputChannelCount: Int = 1,
        outputChannelCount: Int = 0,
        sampleRate: Double = 48_000,
        isDefaultInput: Bool = false
    ) {
        self.uid = uid
        self.name = name
        self.transport = transport
        self.inputChannelCount = inputChannelCount
        self.outputChannelCount = outputChannelCount
        self.sampleRate = sampleRate
        self.isDefaultInput = isDefaultInput
    }

    public var isKeymoteVirtualMic: Bool {
        uid == VirtualMicDriverSpec.deviceUID
    }

    public var isKnownLoopbackVirtualMic: Bool {
        inputChannelCount > 0 &&
            outputChannelCount > 0 &&
            VirtualMicDriverSpec.compatibleLoopbackUIDs.contains(uid)
    }

    /// Process-private / auto-generated CoreAudio aggregate devices (e.g., `CADefaultDeviceAggregate-<pid>-0`
    /// created internally by `AVAudioEngine`) that are not real user-selectable microphones.
    public var isSystemInternalAggregate: Bool {
        Self.isSystemInternalAggregateIdentifier(uid) || Self.isSystemInternalAggregateIdentifier(name)
    }

    public static func isSystemInternalAggregateIdentifier(_ value: String) -> Bool {
        value.hasPrefix("CADefaultDeviceAggregate-") ||
            value.hasPrefix("~:") ||
            value.contains("AggregateDevice-")
    }
}

/// Constants and loopback selection policy for the MIT clean-room `KeymoteMic.driver` HAL plugin
/// (with optional read/write compatibility for already-installed loopback drivers when native driver is absent).
public enum VirtualMicDriverSpec {
    public static let bundleID = "com.xhugoliu.keymote.driver.mic"
    public static let deviceUID = "com.xhugoliu.keymote.mic"
    public static let deviceName = "Keymote Remote Mic"
    public static let installPath = "/Library/Audio/Plug-Ins/HAL/KeymoteMic.driver"

    /// Priority-ordered CoreAudio UIDs usable as the loopback virtual microphone target.
    /// `KeymoteMic.driver` always wins when present; pre-existing loopback devices are optional fallbacks.
    public static let compatibleLoopbackUIDs: [String] = [
        deviceUID,
        "BlackHole2ch_UID",
        "MiRemoteV2ch_UID",
    ]

    public static func selectLoopbackDevice(from devices: [AudioInputDeviceInfo]) -> AudioInputDeviceInfo? {
        for candidateUID in compatibleLoopbackUIDs {
            if let match = devices.first(where: {
                $0.uid == candidateUID && $0.inputChannelCount > 0 && $0.outputChannelCount > 0
            }) {
                return match
            }
        }
        return nil
    }
}

/// User-selected microphone source for voice input sessions triggered via Keymote.
public enum VoiceMicSource: Codable, Equatable, Hashable, Sendable {
    /// Leave macOS default input device untouched (zero-intrusion default).
    case systemDefault
    /// Capture audio from RC003's built-in microphone over BLE ATVV into the virtual mic.
    case remoteMic
    /// Use a specific macOS CoreAudio input device persisted by stable UID.
    case audioDevice(uid: String, name: String)

    public var stableID: String {
        switch self {
        case .systemDefault: return "system_default"
        case .remoteMic: return "remote_mic"
        case .audioDevice(let uid, _): return "device:\(uid)"
        }
    }

    public var isRemoteMic: Bool {
        if case .remoteMic = self { return true }
        return false
    }

    public var displayName: String {
        switch self {
        case .systemDefault: return "跟随系统"
        case .remoteMic: return "遥控器麦"
        case .audioDevice(_, let name): return name
        }
    }

    public var shortLabel: String {
        switch self {
        case .systemDefault: return "系统麦"
        case .remoteMic: return "遥控器麦"
        case .audioDevice(_, let name):
            return name.count > 16 ? String(name.prefix(15)) + "…" : name
        }
    }
}

/// How Keymote routes the selected microphone to third-party voice dictation tools.
public enum VoiceMicRoutingMode: String, Codable, CaseIterable, Hashable, Sendable {
    /// Temporarily switch macOS default input device only during a voice session and restore on end/error.
    case scopedDefaultSwitch
    /// Feed audio to the virtual mic without ever altering macOS system default input.
    case virtualMicOnly

    public var displayName: String {
        switch self {
        case .scopedDefaultSwitch: return "会话自动切麦"
        case .virtualMicOnly: return "仅驱动虚拟麦"
        }
    }

    public var shortDescription: String {
        switch self {
        case .scopedDefaultSwitch: return "说话时临时切换系统默认麦，结束后自动恢复"
        case .virtualMicOnly: return "不改系统默认麦（适合在语音工具内固定选虚拟麦）"
        }
    }
}

/// Persistent configuration for voice microphone source selection & ATVV audio handling.
public struct VoiceMicConfig: Codable, Equatable, Hashable, Sendable {
    public var selectedSource: VoiceMicSource
    public var routingMode: VoiceMicRoutingMode
    public var fallbackToSystemWhenUnavailable: Bool
    public var remoteMicGainPercent: Int
    public var commitGraceMs: Int
    public var drainTimeoutMs: Int
    public var preRollMaxMs: Int

    public init(
        selectedSource: VoiceMicSource = .systemDefault,
        routingMode: VoiceMicRoutingMode = .scopedDefaultSwitch,
        fallbackToSystemWhenUnavailable: Bool = true,
        remoteMicGainPercent: Int = 100,
        commitGraceMs: Int = 250,
        drainTimeoutMs: Int = 350,
        preRollMaxMs: Int = 1500
    ) {
        self.selectedSource = selectedSource
        self.routingMode = routingMode
        self.fallbackToSystemWhenUnavailable = fallbackToSystemWhenUnavailable
        self.remoteMicGainPercent = min(400, max(50, remoteMicGainPercent))
        self.commitGraceMs = max(0, commitGraceMs)
        self.drainTimeoutMs = max(50, drainTimeoutMs)
        self.preRollMaxMs = max(200, preRollMaxMs)
    }
}

/// Decoded BAS v1.1 `2BED` power & charging state for RC003.
public enum RC003PowerState: String, Codable, Equatable, Hashable, Sendable {
    case unknown
    case battery
    case charging
    case externalPowerNotCharging

    public var shortLabel: String? {
        switch self {
        case .unknown, .battery: return nil
        case .charging: return "充电中"
        case .externalPowerNotCharging: return "外接电源"
        }
    }
}

/// Combined RC003 BLE battery readout (`2A19` level + `2BED` status).
public struct RC003BatteryStatus: Codable, Equatable, Hashable, Sendable {
    public let levelPercent: Int?
    public let powerState: RC003PowerState

    public init(levelPercent: Int? = nil, powerState: RC003PowerState = .unknown) {
        self.levelPercent = levelPercent.map { min(100, max(0, $0)) }
        self.powerState = powerState
    }

    public var compactLabel: String? {
        guard let levelPercent else { return powerState.shortLabel }
        if powerState == .charging {
            return "\(levelPercent)% ⚡"
        }
        return "\(levelPercent)%"
    }
}

/// Lifecycle state of the `CoreBluetooth` ATVV audio link to RC003.
public enum BLEAudioConnectionState: Equatable, Hashable, Sendable {
    case idle
    case unauthorized
    case bluetoothOff
    case scanning
    case connecting
    case ready(sampleRate: Double, frameSize: Int)
    case streaming(sessionID: UInt8)
    case error(String)

    public var isReadyForAudio: Bool {
        switch self {
        case .ready, .streaming: return true
        default: return false
        }
    }

    public var shortLabel: String {
        switch self {
        case .idle: return "待机"
        case .unauthorized: return "待蓝牙授权"
        case .bluetoothOff: return "蓝牙未开启"
        case .scanning: return "搜索遥控器…"
        case .connecting: return "连接蓝牙音频…"
        case .ready: return "音频就绪"
        case .streaming: return "遥控器收音中"
        case .error(let msg): return msg
        }
    }
}

/// Resolved effective source for an active or upcoming voice session.
public enum ResolvedVoiceMicSource: Equatable, Hashable, Sendable {
    case systemDefault(fallbackReason: String?)
    case physicalDevice(AudioInputDeviceInfo)
    case remoteMic(virtualDevice: AudioInputDeviceInfo)
    case unavailable(reason: String)

    public var usesRemoteATVV: Bool {
        if case .remoteMic = self { return true }
        return false
    }

    public var targetDeviceUID: String? {
        switch self {
        case .systemDefault, .unavailable: return nil
        case .physicalDevice(let dev): return dev.uid
        case .remoteMic(let dev): return dev.uid
        }
    }
}

/// Pure, unit-testable resolution & source-cycling rules shared across runtime and UI.
public enum VoiceMicSourceResolver {
    public static func physicalInputs(
        from devices: [AudioInputDeviceInfo],
        activeVirtualMic: AudioInputDeviceInfo?
    ) -> [AudioInputDeviceInfo] {
        devices.filter { device in
            guard device.inputChannelCount > 0 else { return false }
            if device.isSystemInternalAggregate || device.isKeymoteVirtualMic || device.isKnownLoopbackVirtualMic {
                return false
            }
            if let activeVirtualMic, device.uid == activeVirtualMic.uid {
                return false
            }
            return true
        }
    }

    public static func resolve(
        config: VoiceMicConfig,
        availableInputs: [AudioInputDeviceInfo],
        activeVirtualMic: AudioInputDeviceInfo?,
        bleReady: Bool
    ) -> ResolvedVoiceMicSource {
        switch config.selectedSource {
        case .systemDefault:
            return .systemDefault(fallbackReason: nil)

        case .audioDevice(let uid, let savedName):
            if let found = availableInputs.first(where: { $0.uid == uid && $0.inputChannelCount > 0 }) {
                return .physicalDevice(found)
            }
            let reason = "\(savedName) 已断开"
            if config.fallbackToSystemWhenUnavailable {
                return .systemDefault(fallbackReason: "\(reason) · 已回退系统麦")
            }
            return .unavailable(reason: reason)

        case .remoteMic:
            guard let virtualDevice = activeVirtualMic else {
                let reason = "未安装遥控器虚拟麦驱动"
                if config.fallbackToSystemWhenUnavailable {
                    return .systemDefault(fallbackReason: "\(reason) · 已回退系统麦")
                }
                return .unavailable(reason: reason)
            }
            guard bleReady else {
                let reason = "遥控器 BLE 音频未就绪"
                if config.fallbackToSystemWhenUnavailable {
                    return .systemDefault(fallbackReason: "\(reason) · 已回退系统麦")
                }
                return .unavailable(reason: reason)
            }
            return .remoteMic(virtualDevice: virtualDevice)
        }
    }

    /// Deterministic cycle order:
    /// - When only one physical mic exists and it is already macOS's default input, deduplicates into a crisp
    ///   2-way toggle (`systemDefault <-> remoteMic`) so double-tapping doesn't pass through a redundant item.
    /// - Otherwise cycles `systemDefault -> remoteMic -> physical inputs...`.
    public static func nextCycledSource(
        current: VoiceMicSource,
        availableInputs: [AudioInputDeviceInfo],
        activeVirtualMic: AudioInputDeviceInfo?
    ) -> VoiceMicSource {
        let physicals = physicalInputs(from: availableInputs, activeVirtualMic: activeVirtualMic)
        let deduplicateSoleDefault = physicals.count == 1 && physicals[0].isDefaultInput && (activeVirtualMic != nil || current.isRemoteMic)

        var candidates: [VoiceMicSource] = [.systemDefault]
        if activeVirtualMic != nil || current.isRemoteMic {
            candidates.append(.remoteMic)
        }
        if !deduplicateSoleDefault {
            for dev in physicals {
                candidates.append(.audioDevice(uid: dev.uid, name: dev.name))
            }
        }

        guard candidates.count > 1 else { return current }

        // If user previously chose the sole default physical mic explicitly, treat it as `.systemDefault`
        // so the next cycle step jumps directly to `.remoteMic` instead of a no-op switch.
        let effectiveCurrentID: String
        if deduplicateSoleDefault,
           case .audioDevice(let uid, _) = current,
           uid == physicals[0].uid {
            effectiveCurrentID = VoiceMicSource.systemDefault.stableID
        } else {
            effectiveCurrentID = current.stableID
        }

        if let idx = candidates.firstIndex(where: { $0.stableID == effectiveCurrentID }) {
            return candidates[(idx + 1) % candidates.count]
        }
        return candidates[0]
    }
}

/// Immutable snapshot of voice microphone state surfaced to UI & HUD.
public struct VoiceSessionSnapshot: Equatable, Sendable {
    public let config: VoiceMicConfig
    public let availableInputs: [AudioInputDeviceInfo]
    public let activeVirtualMic: AudioInputDeviceInfo?
    public let isKeymoteDriverInstalled: Bool
    public let bleState: BLEAudioConnectionState
    public let battery: RC003BatteryStatus
    public let isToggleSessionActive: Bool
    public let isPushToTalkActive: Bool
    public let isRemoteMicStreaming: Bool
    public let remoteStreamElapsedSec: Int?
    public let lastNotice: String?
    public let noticeSequence: UInt64

    public init(
        config: VoiceMicConfig = VoiceMicConfig(),
        availableInputs: [AudioInputDeviceInfo] = [],
        activeVirtualMic: AudioInputDeviceInfo? = nil,
        isKeymoteDriverInstalled: Bool = false,
        bleState: BLEAudioConnectionState = .idle,
        battery: RC003BatteryStatus = RC003BatteryStatus(),
        isToggleSessionActive: Bool = false,
        isPushToTalkActive: Bool = false,
        isRemoteMicStreaming: Bool = false,
        remoteStreamElapsedSec: Int? = nil,
        lastNotice: String? = nil,
        noticeSequence: UInt64 = 0
    ) {
        self.config = config
        self.availableInputs = availableInputs
        self.activeVirtualMic = activeVirtualMic
        self.isKeymoteDriverInstalled = isKeymoteDriverInstalled
        self.bleState = bleState
        self.battery = battery
        self.isToggleSessionActive = isToggleSessionActive
        self.isPushToTalkActive = isPushToTalkActive
        self.isRemoteMicStreaming = isRemoteMicStreaming
        self.remoteStreamElapsedSec = remoteStreamElapsedSec
        self.lastNotice = lastNotice
        self.noticeSequence = noticeSequence
    }

    public var physicalInputs: [AudioInputDeviceInfo] {
        VoiceMicSourceResolver.physicalInputs(from: availableInputs, activeVirtualMic: activeVirtualMic)
    }

    public var defaultSystemInputName: String? {
        availableInputs.first(where: \.isDefaultInput)?.name
    }

    /// Formats a source for UI/HUD display, appending the active macOS default mic in parentheses for `.systemDefault`.
    public func formattedSourceLabel(_ source: VoiceMicSource) -> String {
        switch source {
        case .systemDefault:
            if let name = defaultSystemInputName, !name.isEmpty {
                return "跟随系统（\(name)）"
            }
            return "跟随系统"
        case .remoteMic:
            return "遥控器麦"
        case .audioDevice(_, let name):
            return name
        }
    }

    public var resolvedSource: ResolvedVoiceMicSource {
        VoiceMicSourceResolver.resolve(
            config: config,
            availableInputs: availableInputs,
            activeVirtualMic: activeVirtualMic,
            bleReady: bleState.isReadyForAudio
        )
    }
}
