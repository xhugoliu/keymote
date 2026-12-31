import Foundation
import IOKit
import IOKit.hid
import KeymoteCore

public struct RC003DeviceInfo: Equatable, Sendable {
    public let modelNumber: String
    public let manufacturer: String
    public let firmwareRevision: String
    public let hardwareRevision: String
    public let reportIntervalMicros: Int?

    public init(
        modelNumber: String,
        manufacturer: String,
        firmwareRevision: String,
        hardwareRevision: String,
        reportIntervalMicros: Int?
    ) {
        self.modelNumber = modelNumber
        self.manufacturer = manufacturer
        self.firmwareRevision = firmwareRevision
        self.hardwareRevision = hardwareRevision
        self.reportIntervalMicros = reportIntervalMicros
    }
}

/// Structured status reported by a `KeyEventSource` so UI distinguishes routine states from real alerts
/// without matching localized display text, and re-localizes cleanly on live language switches.
public enum KeySourceStatus: Equatable, Sendable {
    case waiting
    case connected(model: String, firmware: String)
    case disconnected
    case openFailed(Int32)
    case deviceOpenFailed(Int32)
    case custom(String, isAlert: Bool)

    public var isAlert: Bool {
        switch self {
        case .waiting, .connected, .disconnected:
            return false
        case .openFailed, .deviceOpenFailed:
            return true
        case .custom(_, let isAlert):
            return isAlert
        }
    }

    public var localizedMessage: String {
        switch self {
        case .waiting:
            return L10n.tr("hid.waiting")
        case .connected(let model, let firmware):
            return L10n.tr("hid.connected", model, firmware)
        case .disconnected:
            return L10n.tr("hid.disconnected")
        case .openFailed(let code):
            return L10n.tr("hid.openFailed", code)
        case .deviceOpenFailed(let code):
            return L10n.tr("hid.matchOpenFailed", code)
        case .custom(let message, _):
            return message
        }
    }
}

/// Abstract hardware input source protocol so future remotes or controllers can plug into `KeymoteRuntime`.
public protocol KeyEventSource: AnyObject, Sendable {
    var onKeyEdges: (@Sendable ([PhysicalKeyEdge]) -> Void)? { get set }
    var onConnectionChanged: (@Sendable (RC003DeviceInfo?) -> Void)? { get set }
    var onStatusMessage: (@Sendable (String) -> Void)? { get set }
    var onStatusChanged: (@Sendable (KeySourceStatus) -> Void)? { get set }
    func start()
    func stop()
}

public extension KeyEventSource {
    var onStatusChanged: (@Sendable (KeySourceStatus) -> Void)? {
        get { nil }
        set {}
    }
}

/// Monotonic uptime clock matching `IOHIDDeviceRegisterInputReportWithTimeStampCallback` mach ticks.
public enum MonotonicClock {
    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    public static func nowNanoseconds() -> UInt64 {
        nanoseconds(fromMachTicks: mach_absolute_time())
    }

    public static func nanoseconds(fromMachTicks ticks: UInt64) -> UInt64 {
        let numer = UInt64(timebase.numer)
        let denom = UInt64(timebase.denom == 0 ? 1 : timebase.denom)
        if numer == denom { return ticks }
        let scaled = Double(ticks) * Double(numer) / Double(denom)
        guard scaled.isFinite, scaled > 0 else { return 0 }
        return UInt64(min(scaled, Double(UInt64.max)))
    }
}

private func kmDeviceMatched(
    context: UnsafeMutableRawPointer?,
    result: IOReturn,
    sender: UnsafeMutableRawPointer?,
    device: IOHIDDevice
) {
    guard let context else { return }
    Unmanaged<RC003HIDSource>.fromOpaque(context).takeUnretainedValue()
        .handleDeviceMatched(result: result, device: device)
}

private func kmDeviceRemoved(
    context: UnsafeMutableRawPointer?,
    result: IOReturn,
    sender: UnsafeMutableRawPointer?,
    device: IOHIDDevice
) {
    guard let context else { return }
    Unmanaged<RC003HIDSource>.fromOpaque(context).takeUnretainedValue()
        .handleDeviceRemoved(device: device)
}

private func kmManagerInputReport(
    context: UnsafeMutableRawPointer?,
    result: IOReturn,
    sender: UnsafeMutableRawPointer?,
    type: IOHIDReportType,
    reportID: UInt32,
    report: UnsafeMutablePointer<UInt8>,
    reportLength: CFIndex,
    timeStamp: UInt64
) {
    guard let context, result == kIOReturnSuccess, reportLength > 0 else { return }
    let bytes = Array(UnsafeBufferPointer(start: report, count: Int(reportLength)))
    Unmanaged<RC003HIDSource>.fromOpaque(context).takeUnretainedValue()
        .handleInputReport(reportID: reportID, bytes: bytes, machTicks: timeStamp)
}

private func kmDeviceInputReport(
    context: UnsafeMutableRawPointer?,
    result: IOReturn,
    sender: UnsafeMutableRawPointer?,
    type: IOHIDReportType,
    reportID: UInt32,
    report: UnsafeMutablePointer<UInt8>,
    reportLength: CFIndex,
    timeStamp: UInt64
) {
    guard let context, result == kIOReturnSuccess, reportLength > 0 else { return }
    let bytes = Array(UnsafeBufferPointer(start: report, count: Int(reportLength)))
    Unmanaged<RC003HIDSource>.fromOpaque(context).takeUnretainedValue()
        .handleInputReport(reportID: reportID, bytes: bytes, machTicks: timeStamp)
}

/// macOS 27+ verified HID input source for Xiaomi RC003 (`VID 0x2717 / PID 0x32B8`).
/// Registers both device-level and manager-level input report callbacks (deduplicated within 25 ms)
/// so raw reports continue flowing cleanly while `NativeKeyShield` neutralizes native keys.
public final class RC003HIDSource: KeyEventSource, @unchecked Sendable {
    private let lock = NSLock()
    private var manager: IOHIDManager?
    private var runLoopThread: Thread?
    private var hidRunLoop: CFRunLoop?
    private var deviceBuffers: [UInt: (device: IOHIDDevice, ptr: UnsafeMutablePointer<UInt8>, len: Int)] = [:]
    private var recentDedup: [(reportID: UInt32, bytes: [UInt8], ns: UInt64)] = []
    private var edgeTracker = HIDEdgeTracker()

    public var onKeyEdges: (@Sendable ([PhysicalKeyEdge]) -> Void)?
    public var onConnectionChanged: (@Sendable (RC003DeviceInfo?) -> Void)?
    public var onStatusMessage: (@Sendable (String) -> Void)?
    public var onStatusChanged: (@Sendable (KeySourceStatus) -> Void)?

    private func emitStatus(_ status: KeySourceStatus) {
        onStatusChanged?(status)
        onStatusMessage?(status.localizedMessage)
    }

    public init() {}

    public func start() {
        stop()

        let thread = Thread { [weak self] in
            self?.runLoopMain()
        }
        thread.name = "keymote.rc003.hid-runloop"
        thread.qualityOfService = .userInteractive
        lock.lock()
        runLoopThread = thread
        lock.unlock()
        thread.start()
    }

    public func stop() {
        lock.lock()
        let rl = hidRunLoop
        let mgr = manager
        let buffers = deviceBuffers
        deviceBuffers.removeAll()
        recentDedup.removeAll()
        _ = edgeTracker.reset(timestampNs: MonotonicClock.nowNanoseconds())
        manager = nil
        hidRunLoop = nil
        runLoopThread = nil
        lock.unlock()

        for (_, entry) in buffers {
            IOHIDDeviceRegisterInputReportWithTimeStampCallback(entry.device, entry.ptr, entry.len, nil, nil)
            if let rl {
                IOHIDDeviceUnscheduleFromRunLoop(entry.device, rl, CFRunLoopMode.defaultMode.rawValue)
            }
            IOHIDDeviceClose(entry.device, IOOptionBits(kIOHIDOptionsTypeNone))
            entry.ptr.deallocate()
        }

        if let mgr {
            if let rl {
                IOHIDManagerUnscheduleFromRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
            }
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        if let rl {
            CFRunLoopStop(rl)
        }
    }

    private func runLoopMain() {
        guard let rl = CFRunLoopGetCurrent() else { return }
        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDVendorIDKey as String: RC003HardwareSpec.vendorID,
            kIOHIDProductIDKey as String: RC003HardwareSpec.productID,
        ]
        IOHIDManagerSetDeviceMatching(mgr, matching as CFDictionary)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, kmDeviceMatched, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(mgr, kmDeviceRemoved, ctx)
        IOHIDManagerRegisterInputReportWithTimeStampCallback(mgr, kmManagerInputReport, ctx)

        IOHIDManagerScheduleWithRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
        let openRet = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))

        lock.lock()
        manager = mgr
        hidRunLoop = rl
        lock.unlock()

        if openRet != kIOReturnSuccess {
            emitStatus(.openFailed(openRet))
        } else {
            emitStatus(.waiting)
        }

        CFRunLoopRun()
    }

    fileprivate func handleDeviceMatched(result: IOReturn, device: IOHIDDevice) {
        guard result == kIOReturnSuccess else { return }

        let ptrKey = UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
        let openRet = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        if openRet != kIOReturnSuccess {
            emitStatus(.deviceOpenFailed(openRet))
        }

        let maxSize = max(128, intProp(device, kIOHIDMaxInputReportSizeKey) ?? 128)
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: maxSize)
        buffer.initialize(repeating: 0, count: maxSize)

        lock.lock()
        let rl = hidRunLoop
        if let old = deviceBuffers.removeValue(forKey: ptrKey) {
            IOHIDDeviceRegisterInputReportWithTimeStampCallback(old.device, old.ptr, old.len, nil, nil)
            old.ptr.deallocate()
        }
        deviceBuffers[ptrKey] = (device, buffer, maxSize)
        lock.unlock()

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let rl {
            IOHIDDeviceScheduleWithRunLoop(device, rl, CFRunLoopMode.defaultMode.rawValue)
        }
        IOHIDDeviceRegisterInputReportWithTimeStampCallback(
            device,
            buffer,
            maxSize,
            kmDeviceInputReport,
            ctx
        )

        let info = RC003DeviceInfo(
            modelNumber: stringProp(device, kIOHIDModelNumberKey) ?? "RC003",
            manufacturer: stringProp(device, kIOHIDManufacturerKey) ?? "MIOM",
            firmwareRevision: stringProp(device, "kBTFirmwareRevisionKey") ?? "unknown",
            hardwareRevision: stringProp(device, "kBTHardwareRevisionKey") ?? "unknown",
            reportIntervalMicros: intProp(device, kIOHIDReportIntervalKey)
        )
        onConnectionChanged?(info)
        emitStatus(.connected(model: info.modelNumber, firmware: info.firmwareRevision))
    }

    fileprivate func handleDeviceRemoved(device: IOHIDDevice) {
        let ptrKey = UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
        let nowNs = MonotonicClock.nowNanoseconds()

        lock.lock()
        let entry = deviceBuffers.removeValue(forKey: ptrKey)
        let remaining = deviceBuffers.count
        let rl = hidRunLoop
        let releaseEdges = remaining == 0 ? edgeTracker.reset(timestampNs: nowNs) : []
        lock.unlock()

        if let entry {
            IOHIDDeviceRegisterInputReportWithTimeStampCallback(entry.device, entry.ptr, entry.len, nil, nil)
            if let rl {
                IOHIDDeviceUnscheduleFromRunLoop(entry.device, rl, CFRunLoopMode.defaultMode.rawValue)
            }
            IOHIDDeviceClose(entry.device, IOOptionBits(kIOHIDOptionsTypeNone))
            entry.ptr.deallocate()
        }

        if !releaseEdges.isEmpty {
            onKeyEdges?(releaseEdges)
        }
        if remaining == 0 {
            onConnectionChanged?(nil)
            emitStatus(.disconnected)
        }
    }

    fileprivate func handleInputReport(reportID: UInt32, bytes: [UInt8], machTicks: UInt64) {
        let nowNs = MonotonicClock.nanoseconds(fromMachTicks: machTicks)

        lock.lock()
        recentDedup.removeAll {
            let dist = nowNs >= $0.ns ? (nowNs - $0.ns) : ($0.ns - nowNs)
            return dist > 200_000_000
        }
        let isDuplicate = recentDedup.contains { entry in
            let dist = nowNs >= entry.ns ? (nowNs - entry.ns) : (entry.ns - nowNs)
            return entry.reportID == reportID && entry.bytes == bytes && dist <= 25_000_000
        }
        if isDuplicate {
            lock.unlock()
            return
        }
        recentDedup.append((reportID, bytes, nowNs))
        if recentDedup.count > 12 {
            recentDedup.removeFirst(recentDedup.count - 12)
        }

        guard reportID == RC003HardwareSpec.keyboardReportID else {
            lock.unlock()
            return
        }

        let parsed = RC003ReportParser.parse(reportID: reportID, bytes: bytes)
        let edges = edgeTracker.update(keys: parsed.keys, timestampNs: nowNs)
        lock.unlock()

        if !edges.isEmpty {
            onKeyEdges?(edges)
        }
    }

    private func stringProp(_ device: IOHIDDevice, _ key: String) -> String? {
        guard let val = IOHIDDeviceGetProperty(device, key as CFString) else { return nil }
        return val as? String
    }

    private func intProp(_ device: IOHIDDevice, _ key: String) -> Int? {
        guard let val = IOHIDDeviceGetProperty(device, key as CFString) else { return nil }
        return (val as? NSNumber)?.intValue
    }
}
