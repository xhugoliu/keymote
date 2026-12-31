import CoreBluetooth
import Foundation
import KeymoteCore

/// Abstraction over the BLE ATVV audio + battery connection to RC003 (mockable in unit tests).
public protocol BLEAudioSource: AnyObject, Sendable {
    var onStateChanged: (@Sendable (BLEAudioConnectionState) -> Void)? { get set }
    var onBatteryChanged: (@Sendable (RC003BatteryStatus) -> Void)? { get set }
    var onStreamStarted: (@Sendable (UInt8) -> Void)? { get set }
    var onAudioFrame: (@Sendable ([Float]) -> Void)? { get set }
    var onStreamStopped: (@Sendable (UInt8) -> Void)? { get set }

    func setGainPercent(_ percent: Int)
    func startIfAuthorized()
    func start(requestPermissionIfNeeded: Bool)
    func pokeReconnectIfActive()
    func stop()
}

/// CoreBluetooth central bridging Xiaomi Bluetooth Remote 2 Pro (`RC003`) ATVV v1.0 16 kHz audio
/// (`AB5E0001-...`) and Battery Service (`180F` / `2A19` + `2BED`) on a dedicated serial queue.
public final class RC003BLEAudioSource: NSObject, BLEAudioSource, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    public var onStateChanged: (@Sendable (BLEAudioConnectionState) -> Void)?
    public var onBatteryChanged: (@Sendable (RC003BatteryStatus) -> Void)?
    public var onStreamStarted: (@Sendable (UInt8) -> Void)?
    public var onAudioFrame: (@Sendable ([Float]) -> Void)?
    public var onStreamStopped: (@Sendable (UInt8) -> Void)?

    private let bleQueue = DispatchQueue(label: "keymote.ble.atvv", qos: .userInteractive)
    private let defaultsKeyPeripheralUUID = "keymote.ble.rc003.peripheralUUID"

    private let atvvServiceUUID = CBUUID(string: ATVVProtocol.serviceUUID)
    private let atvvTransmitUUID = CBUUID(string: ATVVProtocol.transmitUUID)
    private let atvvAudioUUID = CBUUID(string: ATVVProtocol.audioUUID)
    private let atvvControlUUID = CBUUID(string: ATVVProtocol.controlUUID)
    private let batteryServiceUUID = CBUUID(string: ATVVProtocol.batteryServiceUUID)
    private let batteryLevelUUID = CBUUID(string: ATVVProtocol.batteryLevelCharacteristicUUID)
    private let batteryStatusUUID = CBUUID(string: ATVVProtocol.batteryLevelStatusCharacteristicUUID)
    private let deviceInfoServiceUUID = CBUUID(string: ATVVProtocol.deviceInformationServiceUUID)
    private let modelNumberUUID = CBUUID(string: ATVVProtocol.modelNumberCharacteristicUUID)

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var transmitChar: CBCharacteristic?
    private var audioChar: CBCharacteristic?
    private var controlChar: CBCharacteristic?

    private var subscribedATVVUUIDs = Set<CBUUID>()
    private var capabilitiesRequested = false
    private var capabilities: ATVVCapabilities?
    private var isStreaming = false
    private var activeSessionID: UInt8 = 0
    private var reconnectWorkItem: DispatchWorkItem?
    private var initTimeoutWorkItem: DispatchWorkItem?

    private var gainPercent: Int = 100
    private var frameAccumulator = ATVVFrameAccumulator()
    private var adpcmDecoder = IMAADPCMDecoder()
    private var postProcessor = ATVVPCMPostProcessor()
    private var batteryStatus = RC003BatteryStatus()
    private var currentState: BLEAudioConnectionState = .idle
    private var isActive = false

    public override init() {
        super.init()
    }

    public func setGainPercent(_ percent: Int) {
        let clamped = min(400, max(50, percent))
        bleQueue.async { [weak self] in
            self?.gainPercent = clamped
        }
    }

    public func startIfAuthorized() {
        guard CBManager.authorization == .allowedAlways else {
            return
        }
        start(requestPermissionIfNeeded: false)
    }

    public func start(requestPermissionIfNeeded: Bool) {
        bleQueue.async { [weak self] in
            guard let self else { return }
            if !requestPermissionIfNeeded && CBManager.authorization != .allowedAlways {
                return
            }
            self.isActive = true
            if let existing = self.central {
                self.handleCentralStateLocked(existing)
            } else {
                // Instantiating CBCentralManager triggers macOS Bluetooth permission prompt when notDetermined.
                self.central = CBCentralManager(delegate: self, queue: self.bleQueue)
            }
        }
    }

    public func pokeReconnectIfActive() {
        bleQueue.async { [weak self] in
            guard let self, self.isActive, let central = self.central, central.state == .poweredOn else { return }
            if !self.currentState.isReadyForAudio {
                self.beginDiscoveryOrReconnectLocked(central)
            }
        }
    }

    public func stop() {
        bleQueue.async { [weak self] in
            guard let self else { return }
            self.isActive = false
            self.cancelPendingWorkLocked()
            self.central?.stopScan()
            if let p = self.peripheral {
                self.central?.cancelPeripheralConnection(p)
            }
            self.resetPeripheralStateLocked(notifyStreamStopIfNeeded: true)
            self.publishStateLocked(.idle)
        }
    }

    // MARK: - CBCentralManagerDelegate (always on `bleQueue`)

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        handleCentralStateLocked(central)
    }

    private func handleCentralStateLocked(_ central: CBCentralManager) {
        guard isActive else { return }
        switch central.state {
        case .poweredOn:
            beginDiscoveryOrReconnectLocked(central)
        case .unauthorized:
            publishStateLocked(.unauthorized)
        case .poweredOff:
            resetPeripheralStateLocked(notifyStreamStopIfNeeded: true)
            publishStateLocked(.bluetoothOff)
        case .unsupported:
            publishStateLocked(.error(L10n.tr("voice.ble.unsupported")))
        case .resetting, .unknown:
            break
        @unknown default:
            break
        }
    }

    private func beginDiscoveryOrReconnectLocked(_ central: CBCentralManager) {
        cancelPendingWorkLocked()

        // Already connected & ready? Nothing to redo.
        if let p = peripheral, p.state == .connected, currentState.isReadyForAudio {
            return
        }

        // 1. Prefer already-connected peripherals exposing ATVV (RC003 is typically already paired via HOGP HID).
        let connected = central.retrieveConnectedPeripherals(withServices: [atvvServiceUUID])
        if let matched = connected.first(where: { ATVVProtocol.matchesKnownRemoteName($0.name) }) ?? connected.first {
            connectLocked(peripheral: matched, central: central)
            return
        }

        // 2. Try cached peripheral UUID from previous successful RC003 connection.
        if let saved = UserDefaults.standard.string(forKey: defaultsKeyPeripheralUUID),
           let uuid = UUID(uuidString: saved),
           let cached = central.retrievePeripherals(withIdentifiers: [uuid]).first {
            connectLocked(peripheral: cached, central: central)
            return
        }

        // 3. Scan for peripherals advertising ATVV service.
        publishStateLocked(.scanning)
        central.scanForPeripherals(
            withServices: [atvvServiceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        scheduleReconnectRetryLocked(afterSeconds: 6.0)
    }

    private func connectLocked(peripheral: CBPeripheral, central: CBCentralManager) {
        central.stopScan()
        resetPeripheralStateLocked(notifyStreamStopIfNeeded: false)
        self.peripheral = peripheral
        peripheral.delegate = self
        publishStateLocked(.connecting)
        central.connect(peripheral, options: nil)
        scheduleInitTimeoutLocked(seconds: 8.0)
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        guard isActive else { return }
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        let serviceUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        guard serviceUUIDs.contains(atvvServiceUUID) || ATVVProtocol.matchesKnownRemoteName(localName) else {
            return
        }
        connectLocked(peripheral: peripheral, central: central)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard isActive, peripheral.identifier == self.peripheral?.identifier else { return }
        UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: defaultsKeyPeripheralUUID)
        peripheral.discoverServices([atvvServiceUUID, batteryServiceUUID, deviceInfoServiceUUID])
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard isActive else { return }
        UserDefaults.standard.removeObject(forKey: defaultsKeyPeripheralUUID)
        resetPeripheralStateLocked(notifyStreamStopIfNeeded: true)
        publishStateLocked(.scanning)
        scheduleReconnectRetryLocked(afterSeconds: 3.0)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard isActive else { return }
        resetPeripheralStateLocked(notifyStreamStopIfNeeded: true)
        publishStateLocked(.scanning)
        scheduleReconnectRetryLocked(afterSeconds: 3.0)
    }

    // MARK: - CBPeripheralDelegate (always on `bleQueue`)

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard isActive, error == nil, let services = peripheral.services else {
            scheduleReconnectRetryLocked(afterSeconds: 3.0)
            return
        }
        for service in services {
            switch service.uuid {
            case atvvServiceUUID:
                peripheral.discoverCharacteristics([atvvTransmitUUID, atvvAudioUUID, atvvControlUUID], for: service)
            case batteryServiceUUID:
                peripheral.discoverCharacteristics([batteryLevelUUID, batteryStatusUUID], for: service)
            case deviceInfoServiceUUID:
                peripheral.discoverCharacteristics([modelNumberUUID], for: service)
            default:
                break
            }
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard isActive, error == nil, let chars = service.characteristics else { return }
        for char in chars {
            switch char.uuid {
            case atvvTransmitUUID:
                transmitChar = char
            case atvvAudioUUID:
                audioChar = char
                peripheral.setNotifyValue(true, for: char)
            case atvvControlUUID:
                controlChar = char
                peripheral.setNotifyValue(true, for: char)
            case batteryLevelUUID:
                peripheral.readValue(for: char)
                if char.properties.contains(.notify) {
                    peripheral.setNotifyValue(true, for: char)
                }
            case batteryStatusUUID:
                peripheral.readValue(for: char)
                if char.properties.contains(.notify) {
                    peripheral.setNotifyValue(true, for: char)
                }
            case modelNumberUUID:
                peripheral.readValue(for: char)
            default:
                break
            }
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard isActive, error == nil else { return }
        if characteristic.isNotifying,
           (characteristic.uuid == atvvAudioUUID || characteristic.uuid == atvvControlUUID) {
            subscribedATVVUUIDs.insert(characteristic.uuid)
            maybeRequestCapabilitiesLocked(peripheral)
        }
    }

    private func maybeRequestCapabilitiesLocked(_ peripheral: CBPeripheral) {
        guard !capabilitiesRequested,
              subscribedATVVUUIDs.contains(atvvAudioUUID),
              subscribedATVVUUIDs.contains(atvvControlUUID),
              let tx = transmitChar else {
            return
        }
        capabilitiesRequested = true
        let writeType: CBCharacteristicWriteType = tx.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(ATVVProtocol.getCapabilitiesV10, for: tx, type: writeType)
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard isActive, error == nil, let data = characteristic.value else { return }

        switch characteristic.uuid {
        case atvvControlUUID:
            handleATVVControlLocked(data)

        case atvvAudioUUID:
            handleATVVAudioChunkLocked(data)

        case batteryLevelUUID:
            if let level = RC003BatteryDecoder.decodeLevel(data) {
                batteryStatus = RC003BatteryStatus(levelPercent: level, powerState: batteryStatus.powerState)
                onBatteryChanged?(batteryStatus)
            }

        case batteryStatusUUID:
            let power = RC003BatteryDecoder.decodePowerState(data)
            batteryStatus = RC003BatteryStatus(levelPercent: batteryStatus.levelPercent, powerState: power)
            onBatteryChanged?(batteryStatus)

        default:
            break
        }
    }

    // MARK: - ATVV Packet Handling

    private func handleATVVControlLocked(_ data: Data) {
        switch ATVVControlEvent.parse(data) {
        case .capabilities(let caps):
            initTimeoutWorkItem?.cancel()
            initTimeoutWorkItem = nil
            guard caps.supports16kHz else {
                publishStateLocked(.error(L10n.tr("voice.ble.unsupportedRate")))
                if let p = peripheral {
                    central?.cancelPeripheralConnection(p)
                }
                return
            }
            capabilities = caps
            frameAccumulator.reset(frameSize: caps.frameSize)
            publishStateLocked(.ready(sampleRate: caps.sampleRate, frameSize: caps.frameSize))

        case .audioStart(_, _, let sessionID):
            initTimeoutWorkItem?.cancel()
            initTimeoutWorkItem = nil
            let frameSize = capabilities?.frameSize ?? ATVVProtocol.defaultFrameSizeBytes
            frameAccumulator.reset(frameSize: frameSize)
            adpcmDecoder.reset()
            postProcessor.reset()
            isStreaming = true
            activeSessionID = sessionID
            publishStateLocked(.streaming(sessionID: sessionID))
            onStreamStarted?(sessionID)

        case .audioSync(_, let predictor, let stepIndex):
            adpcmDecoder.reset(predictor: Int(predictor), stepIndex: Int(stepIndex))

        case .audioStop(let reason):
            if let remainder = frameAccumulator.flushRemainder() {
                emitDecodedFrameLocked(remainder)
            }
            let wasStreaming = isStreaming
            isStreaming = false
            let caps = capabilities ?? ATVVCapabilities()
            publishStateLocked(.ready(sampleRate: caps.sampleRate, frameSize: caps.frameSize))
            if wasStreaming {
                onStreamStopped?(reason)
            }

        case .unknown:
            break
        }
    }

    private func handleATVVAudioChunkLocked(_ data: Data) {
        if !isStreaming {
            // Defensive: if audio packets arrive just before AUDIO_START notification, start streaming immediately.
            let frameSize = capabilities?.frameSize ?? ATVVProtocol.defaultFrameSizeBytes
            frameAccumulator.reset(frameSize: frameSize)
            adpcmDecoder.reset()
            postProcessor.reset()
            isStreaming = true
            activeSessionID = 0
            publishStateLocked(.streaming(sessionID: 0))
            onStreamStarted?(0)
        }
        let frames = frameAccumulator.append(data)
        for frame in frames {
            emitDecodedFrameLocked(frame)
        }
    }

    private func emitDecodedFrameLocked(_ frame: Data) {
        let pcm = adpcmDecoder.decode(frame)
        guard !pcm.isEmpty else { return }
        let floats = postProcessor.processToFloat32(pcm, gainPercent: gainPercent)
        if !floats.isEmpty {
            onAudioFrame?(floats)
        }
    }

    // MARK: - Helpers

    private func resetPeripheralStateLocked(notifyStreamStopIfNeeded: Bool) {
        let wasStreaming = isStreaming
        isStreaming = false
        capabilitiesRequested = false
        capabilities = nil
        transmitChar = nil
        audioChar = nil
        controlChar = nil
        subscribedATVVUUIDs.removeAll()
        frameAccumulator.reset()
        adpcmDecoder.reset()
        postProcessor.reset()
        peripheral = nil
        initTimeoutWorkItem?.cancel()
        initTimeoutWorkItem = nil

        if wasStreaming && notifyStreamStopIfNeeded {
            onStreamStopped?(0xFF)
        }
    }

    private func cancelPendingWorkLocked() {
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        initTimeoutWorkItem?.cancel()
        initTimeoutWorkItem = nil
    }

    private func scheduleReconnectRetryLocked(afterSeconds: TimeInterval) {
        reconnectWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isActive, let central = self.central, central.state == .poweredOn else { return }
            self.beginDiscoveryOrReconnectLocked(central)
        }
        reconnectWorkItem = item
        bleQueue.asyncAfter(deadline: .now() + afterSeconds, execute: item)
    }

    private func scheduleInitTimeoutLocked(seconds: TimeInterval) {
        initTimeoutWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isActive, !self.currentState.isReadyForAudio else { return }
            if let p = self.peripheral {
                self.central?.cancelPeripheralConnection(p)
            }
            self.scheduleReconnectRetryLocked(afterSeconds: 3.0)
        }
        initTimeoutWorkItem = item
        bleQueue.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func publishStateLocked(_ newState: BLEAudioConnectionState) {
        guard currentState != newState else { return }
        currentState = newState
        onStateChanged?(newState)
    }
}
