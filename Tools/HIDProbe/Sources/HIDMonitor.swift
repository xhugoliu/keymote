import Foundation
import IOKit
import IOKit.hid

struct DeviceSnapshot: Equatable, Sendable {
    let modelNumber: String
    let manufacturer: String
    let firmwareRevision: String
    let hardwareRevision: String
    let reportIntervalMicros: Int?
    let openMode: String
    let activePaths: String
}

/// Safely neutralizes macOS native key actions (Power sleep, Vol±, TV `~`, Enter, F5)
/// ONLY for Xiaomi RC001/RC003 (`VID 0x2717 / PID 0x32B8`) via Apple's documented `hidutil`
/// `UserKeyMapping` property, and restores the exact original mappings on disable or exit.
final class NativeKeyShield: @unchecked Sendable {
    private let lock = NSLock()
    private var isApplied = false
    private var previousMappingJSON: String?

    private static let matchingJSON = #"{"VendorID":10007,"ProductID":12984}"#
    private static let neutralizedUsages: [UInt64] = [
        0x28, 0x35, 0x3E, 0x4A, 0x4F, 0x50, 0x51, 0x52, 0x65, 0x66, 0x80, 0x81, 0xF1,
    ]

    var active: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isApplied
    }

    @discardableResult
    func enable() -> (ok: Bool, detail: String) {
        lock.lock()
        if isApplied {
            lock.unlock()
            return (true, "已开启防误触屏蔽")
        }
        lock.unlock()

        let current = runHidutil(["property", "--matching", Self.matchingJSON, "--get", "UserKeyMapping"])
        let pairs = Self.neutralizedUsages.map { usage -> String in
            let src = (UInt64(0x07) << 32) | usage
            return #"{"HIDKeyboardModifierMappingSrc":\#(src),"HIDKeyboardModifierMappingDst":0}"#
        }.joined(separator: ",")
        let payload = #"{"UserKeyMapping":[\#(pairs)]}"#

        let res = runHidutil(["property", "--matching", Self.matchingJSON, "--set", payload])
        if res.status == 0 {
            lock.lock()
            previousMappingJSON = current.stdout
            isApplied = true
            lock.unlock()
            return (true, "已屏蔽 RC003 原生系统按键（退出自动恢复）")
        } else {
            return (false, "hidutil 设置失败 (code \(res.status)): \(res.stderr)")
        }
    }

    @discardableResult
    func disable() -> (ok: Bool, detail: String) {
        lock.lock()
        let wasApplied = isApplied
        let saved = previousMappingJSON
        isApplied = false
        previousMappingJSON = nil
        lock.unlock()

        guard wasApplied else { return (true, "未启用") }
        _ = saved // Standard restore clears UserKeyMapping back to default empty array.
        let res = runHidutil(["property", "--matching", Self.matchingJSON, "--set", #"{"UserKeyMapping":[]}"#])
        if res.status == 0 {
            return (true, "已恢复 RC003 原生按键映射")
        }
        return (false, "恢复失败 (code \(res.status)): \(res.stderr)")
    }

    private func runHidutil(_ arguments: [String]) -> (status: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        proc.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        do {
            try proc.run()
            proc.waitUntilExit()
            let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            return (proc.terminationStatus, out, err)
        } catch {
            return (-1, "", error.localizedDescription)
        }
    }
}

private func probeDeviceMatched(
    context: UnsafeMutableRawPointer?,
    result: IOReturn,
    sender: UnsafeMutableRawPointer?,
    device: IOHIDDevice
) {
    guard let context else { return }
    Unmanaged<RC003HIDMonitor>.fromOpaque(context).takeUnretainedValue()
        .handleDeviceMatched(result: result, device: device)
}

private func probeDeviceRemoved(
    context: UnsafeMutableRawPointer?,
    result: IOReturn,
    sender: UnsafeMutableRawPointer?,
    device: IOHIDDevice
) {
    guard let context else { return }
    Unmanaged<RC003HIDMonitor>.fromOpaque(context).takeUnretainedValue()
        .handleDeviceRemoved(device: device)
}

private func probeManagerInputReport(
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
    Unmanaged<RC003HIDMonitor>.fromOpaque(context).takeUnretainedValue()
        .handleInputReport(reportID: reportID, bytes: bytes, machTicks: timeStamp, source: "manager")
}

private func probeDeviceInputReport(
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
    Unmanaged<RC003HIDMonitor>.fromOpaque(context).takeUnretainedValue()
        .handleInputReport(reportID: reportID, bytes: bytes, machTicks: timeStamp, source: "device")
}

/// Low-level IOHID monitor tuned for macOS 27+:
/// Registers BOTH per-device (`IOHIDDeviceRegisterInputReportWithTimeStampCallback`)
/// and manager-level callbacks so raw reports continue arriving even when `UserKeyMapping`
/// neutralizes native system actions, deduplicating identical reports within 25 ms.
final class RC003HIDMonitor: @unchecked Sendable {
    static let targetVendorID = 0x2717
    static let targetProductID = 0x32B8

    private let lock = NSLock()
    private var manager: IOHIDManager?
    private var runLoopThread: Thread?
    private var hidRunLoop: CFRunLoop?
    private var deviceBuffers: [UInt: (device: IOHIDDevice, ptr: UnsafeMutablePointer<UInt8>, len: Int)] = [:]
    private var recentDedup: [(reportID: UInt32, bytes: [UInt8], ns: UInt64)] = []
    private var sequenceCounter: UInt64 = 0
    private var lastAcceptedMs: Int?

    var onReport: (@Sendable (ParsedHIDReport) -> Void)?
    var onConnectionChanged: (@Sendable (DeviceSnapshot?) -> Void)?
    var onStatusMessage: (@Sendable (String) -> Void)?

    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    static func checkInputMonitoringPermission() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    @discardableResult
    static func requestInputMonitoringPermission() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    func start() {
        stop()

        let thread = Thread { [weak self] in
            self?.runLoopMain()
        }
        thread.name = "keymote.hid-probe.runloop"
        lock.lock()
        runLoopThread = thread
        lock.unlock()
        thread.start()
    }

    func stop() {
        lock.lock()
        let rl = hidRunLoop
        let mgr = manager
        let buffers = deviceBuffers
        deviceBuffers.removeAll()
        manager = nil
        hidRunLoop = nil
        runLoopThread = nil
        lock.unlock()

        for (_, entry) in buffers {
            IOHIDDeviceRegisterInputReportWithTimeStampCallback(
                entry.device, entry.ptr, entry.len, nil, nil
            )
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
            kIOHIDVendorIDKey as String: Self.targetVendorID,
            kIOHIDProductIDKey as String: Self.targetProductID,
        ]
        IOHIDManagerSetDeviceMatching(mgr, matching as CFDictionary)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, probeDeviceMatched, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(mgr, probeDeviceRemoved, ctx)
        IOHIDManagerRegisterInputReportWithTimeStampCallback(mgr, probeManagerInputReport, ctx)

        IOHIDManagerScheduleWithRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
        let openRet = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))

        lock.lock()
        manager = mgr
        hidRunLoop = rl
        lock.unlock()

        if openRet != kIOReturnSuccess {
            onStatusMessage?("IOHIDManagerOpen 返回错误码 \(openRet)（请检查「输入监控」权限）")
        } else {
            onStatusMessage?("HID 监听已就绪，正在等待 RC003 设备…")
        }

        CFRunLoopRun()
    }

    fileprivate func handleDeviceMatched(result: IOReturn, device: IOHIDDevice) {
        guard result == kIOReturnSuccess else { return }

        let ptrKey = UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
        let openRet = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        let openDesc: String
        if openRet == kIOReturnSuccess {
            openDesc = "monitored"
        } else {
            openDesc = "open_err(\(openRet))"
            onStatusMessage?("设备匹配但 IOHIDDeviceOpen 失败: \(openRet)（若为 -536870174 请授予输入监控权限并重启探针）")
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
            probeDeviceInputReport,
            ctx
        )

        let snapshot = DeviceSnapshot(
            modelNumber: stringProp(device, kIOHIDModelNumberKey) ?? "RC003",
            manufacturer: stringProp(device, kIOHIDManufacturerKey) ?? "MIOM",
            firmwareRevision: stringProp(device, "kBTFirmwareRevisionKey") ?? "unknown",
            hardwareRevision: stringProp(device, "kBTHardwareRevisionKey") ?? "unknown",
            reportIntervalMicros: intProp(device, kIOHIDReportIntervalKey),
            openMode: openDesc,
            activePaths: "device+manager"
        )
        onConnectionChanged?(snapshot)
        onStatusMessage?("已连接 \(snapshot.modelNumber)（\(snapshot.manufacturer) · FW \(snapshot.firmwareRevision) · \(openDesc)）")
    }

    fileprivate func handleDeviceRemoved(device: IOHIDDevice) {
        let ptrKey = UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
        lock.lock()
        let entry = deviceBuffers.removeValue(forKey: ptrKey)
        let remaining = deviceBuffers.count
        let rl = hidRunLoop
        lock.unlock()

        if let entry {
            IOHIDDeviceRegisterInputReportWithTimeStampCallback(entry.device, entry.ptr, entry.len, nil, nil)
            if let rl {
                IOHIDDeviceUnscheduleFromRunLoop(entry.device, rl, CFRunLoopMode.defaultMode.rawValue)
            }
            IOHIDDeviceClose(entry.device, IOOptionBits(kIOHIDOptionsTypeNone))
            entry.ptr.deallocate()
        }

        if remaining == 0 {
            onConnectionChanged?(nil)
            onStatusMessage?("RC003 已断开，等待重连（按任意键唤醒遥控器）…")
        }
    }

    fileprivate func handleInputReport(
        reportID: UInt32,
        bytes: [UInt8],
        machTicks: UInt64,
        source: String
    ) {
        let nowNs = Self.uptimeNanoseconds(fromMachTicks: machTicks)
        let nowMs = Int(nowNs / 1_000_000)

        lock.lock()
        // Deduplicate identical manager+device callback pairs within 25 ms.
        recentDedup.removeAll { nowNs >= $0.ns ? (nowNs - $0.ns) > 200_000_000 : ($0.ns - nowNs) > 200_000_000 }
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

        sequenceCounter += 1
        let seq = sequenceCounter
        let delta = lastAcceptedMs.map { max(0, nowMs - $0) } ?? 0
        lastAcceptedMs = nowMs
        lock.unlock()

        let parsed = RC003ReportParser.parse(
            sequence: seq,
            uptimeMs: nowMs,
            deltaMs: delta,
            reportID: reportID,
            bytes: bytes,
            sourcePath: source
        )
        onReport?(parsed)
    }

    private static func uptimeNanoseconds(fromMachTicks ticks: UInt64) -> UInt64 {
        let numer = UInt64(timebase.numer)
        let denom = UInt64(timebase.denom == 0 ? 1 : timebase.denom)
        if numer == denom { return ticks }
        let scaled = Double(ticks) * Double(numer) / Double(denom)
        guard scaled.isFinite, scaled > 0 else { return 0 }
        return UInt64(min(scaled, Double(UInt64.max)))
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
