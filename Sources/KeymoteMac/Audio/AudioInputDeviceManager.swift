import CoreAudio
import Foundation
import KeymoteCore

/// Abstraction over host CoreAudio input device enumeration & default input switching (mockable in tests).
public protocol AudioInputRouting: AnyObject, Sendable {
    func listDevices() -> [AudioInputDeviceInfo]
    func defaultInputDeviceUID() -> String?
    @discardableResult
    func setDefaultInputDevice(uid: String) -> Bool
    func isKeymoteDriverInstalledOnDisk() -> Bool
    func startObservingChanges(_ handler: @escaping @Sendable () -> Void)
    func stopObservingChanges()
}

/// CoreAudio-backed manager for discovering input devices, observing hot-plug/default changes,
/// and switching macOS's default input device cleanly during voice sessions.
public final class CoreAudioInputDeviceManager: AudioInputRouting, @unchecked Sendable {
    private let listenerQueue = DispatchQueue(label: "keymote.audio.devices", qos: .userInitiated)
    private let lock = NSLock()
    private var devicesListenerBlock: AudioObjectPropertyListenerBlock?
    private var defaultInputListenerBlock: AudioObjectPropertyListenerBlock?

    public init() {}

    deinit {
        stopObservingChanges()
    }

    public func isKeymoteDriverInstalledOnDisk() -> Bool {
        FileManager.default.fileExists(atPath: VirtualMicDriverSpec.installPath)
    }

    public func defaultInputDeviceUID() -> String? {
        guard let deviceID = Self.defaultInputDeviceID() else { return nil }
        return Self.stringProperty(deviceID: deviceID, selector: kAudioDevicePropertyDeviceUID)
    }

    @discardableResult
    public func setDefaultInputDevice(uid: String) -> Bool {
        guard let deviceID = Self.deviceID(forUID: uid) else { return false }
        guard Self.channelCount(deviceID: deviceID, scope: kAudioDevicePropertyScopeInput) > 0 else {
            return false
        }
        var mutableID = deviceID
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &mutableID
        )
        return status == noErr
    }

    public func listDevices() -> [AudioInputDeviceInfo] {
        let defaultID = Self.defaultInputDeviceID()
        let deviceIDs = Self.allDeviceIDs()
        var results: [AudioInputDeviceInfo] = []
        results.reserveCapacity(deviceIDs.count)

        for deviceID in deviceIDs {
            guard !Self.isHiddenDevice(deviceID: deviceID) else { continue }
            guard !Self.isAutoAggregateDevice(deviceID: deviceID) else { continue }
            guard let uid = Self.stringProperty(deviceID: deviceID, selector: kAudioDevicePropertyDeviceUID),
                  !uid.isEmpty,
                  let name = Self.stringProperty(deviceID: deviceID, selector: kAudioObjectPropertyName),
                  !name.isEmpty else {
                continue
            }
            guard !AudioInputDeviceInfo.isSystemInternalAggregateIdentifier(uid),
                  !AudioInputDeviceInfo.isSystemInternalAggregateIdentifier(name) else {
                continue
            }
            let inputChannels = Self.channelCount(deviceID: deviceID, scope: kAudioDevicePropertyScopeInput)
            let outputChannels = Self.channelCount(deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput)
            guard inputChannels > 0 else { continue }

            let transport = Self.transportKind(deviceID: deviceID)
            let sampleRate = Self.nominalSampleRate(deviceID: deviceID) ?? 48_000
            results.append(
                AudioInputDeviceInfo(
                    uid: uid,
                    name: name,
                    transport: transport,
                    inputChannelCount: inputChannels,
                    outputChannelCount: outputChannels,
                    sampleRate: sampleRate,
                    isDefaultInput: deviceID == defaultID
                )
            )
        }

        return results.sorted { lhs, rhs in
            if lhs.isDefaultInput != rhs.isDefaultInput {
                return lhs.isDefaultInput
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    public func startObservingChanges(_ handler: @escaping @Sendable () -> Void) {
        stopObservingChanges()

        let devicesBlock: AudioObjectPropertyListenerBlock = { _, _ in
            handler()
        }
        let defaultBlock: AudioObjectPropertyListenerBlock = { _, _ in
            handler()
        }

        var devicesAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var defaultAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &devicesAddress,
            listenerQueue,
            devicesBlock
        )
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &defaultAddress,
            listenerQueue,
            defaultBlock
        )

        lock.lock()
        devicesListenerBlock = devicesBlock
        defaultInputListenerBlock = defaultBlock
        lock.unlock()
    }

    public func stopObservingChanges() {
        lock.lock()
        let devicesBlock = devicesListenerBlock
        let defaultBlock = defaultInputListenerBlock
        devicesListenerBlock = nil
        defaultInputListenerBlock = nil
        lock.unlock()

        if let devicesBlock {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                listenerQueue,
                devicesBlock
            )
        }
        if let defaultBlock {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultInputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                listenerQueue,
                defaultBlock
            )
        }
    }

    // MARK: - CoreAudio Helpers

    public static func deviceID(forUID uid: String) -> AudioDeviceID? {
        for id in allDeviceIDs() {
            if stringProperty(deviceID: id, selector: kAudioDevicePropertyDeviceUID) == uid {
                return id
            }
        }
        return nil
    }

    private static func allDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize
        ) == noErr, dataSize > 0 else {
            return []
        }
        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var ids = Array(repeating: AudioDeviceID(kAudioObjectUnknown), count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize,
            &ids
        ) == noErr else {
            return []
        }
        return ids.filter { $0 != AudioDeviceID(kAudioObjectUnknown) }
    }

    private static func defaultInputDeviceID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var dataSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize,
            &deviceID
        )
        guard status == noErr, deviceID != AudioDeviceID(kAudioObjectUnknown) else {
            return nil
        }
        return deviceID
    }

    private static func stringProperty(deviceID: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var unmanagedRef: Unmanaged<CFString>?
        var dataSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &unmanagedRef)
        guard status == noErr, let ref = unmanagedRef else { return nil }
        return ref.takeRetainedValue() as String
    }

    private static func isHiddenDevice(deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyIsHidden,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        var hidden: UInt32 = 0
        var dataSize = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &hidden)
        return status == noErr && hidden != 0
    }

    private static func isAutoAggregateDevice(deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var rawType: UInt32 = 0
        var dataSize = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &rawType) == noErr else {
            return false
        }
        // 'fgrp' = kAudioDeviceTransportTypeAutoAggregate (process-private AVAudioEngine / HAL aggregates)
        return rawType == 0x66677270
    }

    private static func nominalSampleRate(deviceID: AudioDeviceID) -> Double? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var rate: Float64 = 0
        var dataSize = UInt32(MemoryLayout<Float64>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &rate) == noErr, rate > 0 else {
            return nil
        }
        return rate
    }

    private static func transportKind(deviceID: AudioDeviceID) -> AudioTransportKind {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var rawType: UInt32 = 0
        var dataSize = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &rawType) == noErr else {
            return .other
        }
        switch rawType {
        case kAudioDeviceTransportTypeBuiltIn: return .builtIn
        case kAudioDeviceTransportTypeUSB: return .usb
        case kAudioDeviceTransportTypeBluetooth: return .bluetooth
        case kAudioDeviceTransportTypeBluetoothLE: return .bluetoothLE
        case kAudioDeviceTransportTypeVirtual: return .virtual
        case kAudioDeviceTransportTypeAggregate: return .aggregate
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return .hdmi
        default: return .other
        }
    }

    public static func channelCount(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &dataSize) == noErr, dataSize > 0 else {
            return 0
        }
        let rawBuffer = UnsafeMutableRawPointer.allocate(
            byteCount: Int(dataSize),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawBuffer.deallocate() }

        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, rawBuffer) == noErr else {
            return 0
        }
        let listPtr = rawBuffer.bindMemory(to: AudioBufferList.self, capacity: 1)
        let buffers = UnsafeMutableAudioBufferListPointer(listPtr)
        return buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    /// Ensures the output stream on a loopback virtual device is unmuted and audible (volume >= 1.0).
    public static func ensureOutputAudible(deviceID: AudioDeviceID) {
        let elements: [AudioObjectPropertyElement] = [kAudioObjectPropertyElementMain, 1, 2]
        for element in elements {
            var muteAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &muteAddr) {
                var settable: DarwinBoolean = false
                if AudioObjectIsPropertySettable(deviceID, &muteAddr, &settable) == noErr, settable.boolValue {
                    var unmuted: UInt32 = 0
                    AudioObjectSetPropertyData(
                        deviceID,
                        &muteAddr,
                        0,
                        nil,
                        UInt32(MemoryLayout<UInt32>.size),
                        &unmuted
                    )
                }
            }

            var volAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &volAddr) {
                var settable: DarwinBoolean = false
                if AudioObjectIsPropertySettable(deviceID, &volAddr, &settable) == noErr, settable.boolValue {
                    var fullVolume: Float32 = 1.0
                    AudioObjectSetPropertyData(
                        deviceID,
                        &volAddr,
                        0,
                        nil,
                        UInt32(MemoryLayout<Float32>.size),
                        &fullVolume
                    )
                }
            }
        }
    }
}
