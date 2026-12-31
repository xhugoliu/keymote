import Foundation
import IOKit
import IOKit.hid
import KeymoteCore

/// Result of running `/usr/bin/hidutil`.
public struct HidutilCommandResult: Equatable, Sendable {
    public let status: Int32
    public let stdout: String
    public let stderr: String

    public init(status: Int32, stdout: String, stderr: String) {
        self.status = status
        self.stdout = stdout
        self.stderr = stderr
    }
}

public typealias HidutilCommandRunner = @Sendable ([String]) -> HidutilCommandResult

/// Parsed `hidutil property --matching ... --get/--set UserKeyMapping` output.
public struct HidutilMappingReport: Equatable, Sendable {
    /// Maps each matched `IOHIDEventService` RegistryID to whether every expected
    /// usage is currently neutralized (`HIDKeyboardModifierMappingDst == 0`).
    public let services: [UInt64: Bool]

    public init(services: [UInt64: Bool]) {
        self.services = services
    }

    public var hasAnyService: Bool { !services.isEmpty }

    public var allServicesShielded: Bool {
        !services.isEmpty && services.values.allSatisfy { $0 }
    }

    public func areAllShielded(_ registryIDs: Set<UInt64>) -> Bool {
        !registryIDs.isEmpty && registryIDs.allSatisfy { services[$0] == true }
    }

    public static func parse(stdout: String, expectedSrcUsages: Set<UInt64>) -> HidutilMappingReport {
        var sections: [(registryID: UInt64, body: String)] = []
        var currentID: UInt64?
        var currentLines: [String] = []

        func flushSection() {
            if let rid = currentID {
                sections.append((rid, currentLines.joined(separator: "\n")))
            }
            currentID = nil
            currentLines.removeAll(keepingCapacity: true)
        }

        for rawLine in stdout.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let parts = trimmed.split(
                maxSplits: 2,
                omittingEmptySubsequences: true,
                whereSeparator: \.isWhitespace
            )
            if parts.count >= 2, parts[1] == "UserKeyMapping", let rid = parseHexUInt64(parts[0]) {
                flushSection()
                currentID = rid
                if parts.count == 3 {
                    currentLines.append(String(parts[2]))
                }
            } else if currentID != nil {
                currentLines.append(line)
            }
        }
        flushSection()

        var services: [UInt64: Bool] = [:]
        for section in sections {
            let neutralized = extractNeutralizedSources(from: section.body)
            let isComplete = !expectedSrcUsages.isEmpty && expectedSrcUsages.isSubset(of: neutralized)
            services[section.registryID] = isComplete
        }
        return HidutilMappingReport(services: services)
    }

    private static func extractNeutralizedSources(from body: String) -> Set<UInt64> {
        var neutralized: Set<UInt64> = []
        var cursor = body.startIndex

        while let openIdx = body[cursor...].firstIndex(of: "{"),
              let closeIdx = body[openIdx...].firstIndex(of: "}") {
            let block = body[body.index(after: openIdx)..<closeIdx]
            var src: UInt64?
            var dst: UInt64?

            for rawEntry in block.split(whereSeparator: { $0 == ";" || $0.isNewline }) {
                let entry = rawEntry.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !entry.isEmpty, let eqIdx = entry.firstIndex(of: "=") else { continue }
                let key = entry[..<eqIdx]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                let valToken = entry[entry.index(after: eqIdx)...]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))

                if key == "HIDKeyboardModifierMappingSrc" {
                    src = parseIntegerUInt64(valToken)
                } else if key == "HIDKeyboardModifierMappingDst" {
                    dst = parseIntegerUInt64(valToken)
                }
            }

            if let src, dst == 0 {
                neutralized.insert(src)
            }
            cursor = body.index(after: closeIdx)
        }

        return neutralized
    }

    private static func parseHexUInt64<S: StringProtocol>(_ token: S) -> UInt64? {
        var s = String(token).trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("0x") || s.hasPrefix("0X") {
            s.removeFirst(2)
        }
        guard !s.isEmpty else { return nil }
        return UInt64(s, radix: 16)
    }

    private static func parseIntegerUInt64<S: StringProtocol>(_ token: S) -> UInt64? {
        var s = String(token).trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("0x") || s.hasPrefix("0X") {
            s.removeFirst(2)
            return UInt64(s, radix: 16)
        }
        return UInt64(s, radix: 10)
    }
}

/// Watches IORegistry for new `IOHIDEventService` instances (e.g. `AppleUserHIDEventService`)
/// matching the target HID device so `NativeKeyShield` re-applies `UserKeyMapping` right when
/// Bluetooth reconnects or DriverKit recreates the HID event service.
public protocol HIDEventServiceWatching: AnyObject, Sendable {
    /// Starts watching and returns any currently registered matching service RegistryIDs.
    @discardableResult
    func start(onMatched: @escaping @Sendable (Set<UInt64>) -> Void) -> Set<UInt64>
    func stop()
}

private func kmHIDEventServiceMatched(
    refCon: UnsafeMutableRawPointer?,
    iterator: io_iterator_t
) {
    guard let refCon else {
        NativeKeyShieldIOKitWatcher.drainRegistryIDs(from: iterator)
        return
    }
    Unmanaged<NativeKeyShieldIOKitWatcher>.fromOpaque(refCon).takeUnretainedValue()
        .handleMatched(iterator: iterator)
}

/// Public IOKit `IOServiceAddMatchingNotification` watcher for RC003 `IOHIDEventService` arrivals.
final class NativeKeyShieldIOKitWatcher: HIDEventServiceWatching, @unchecked Sendable {
    private let vendorID: Int
    private let productID: Int
    private let watchQueue = DispatchQueue(label: "keymote.shield.iokit-watch", qos: .userInitiated)
    private let queueKey = DispatchSpecificKey<UInt8>()
    private var notifyPort: IONotificationPortRef?
    private var matchedIterator: io_iterator_t = 0
    private var onMatched: (@Sendable (Set<UInt64>) -> Void)?

    init(
        vendorID: Int = RC003HardwareSpec.vendorID,
        productID: Int = RC003HardwareSpec.productID
    ) {
        self.vendorID = vendorID
        self.productID = productID
        watchQueue.setSpecific(key: queueKey, value: 1)
    }

    deinit {
        stop()
    }

    @discardableResult
    func start(onMatched: @escaping @Sendable (Set<UInt64>) -> Void) -> Set<UInt64> {
        runOnWatchQueueSync {
            stopLocked()
            self.onMatched = onMatched

            guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
                return []
            }
            IONotificationPortSetDispatchQueue(port, watchQueue)

            guard let matching = IOServiceMatching("IOHIDEventService") as NSMutableDictionary? else {
                IONotificationPortSetDispatchQueue(port, nil)
                IONotificationPortDestroy(port)
                return []
            }
            matching[kIOPropertyMatchKey] = [
                kIOHIDVendorIDKey: vendorID,
                kIOHIDProductIDKey: productID,
            ]

            var iterator: io_iterator_t = 0
            let refCon = Unmanaged.passUnretained(self).toOpaque()
            let kr = IOServiceAddMatchingNotification(
                port,
                kIOMatchedNotification,
                matching,
                kmHIDEventServiceMatched,
                refCon,
                &iterator
            )
            guard kr == KERN_SUCCESS else {
                IONotificationPortSetDispatchQueue(port, nil)
                IONotificationPortDestroy(port)
                return []
            }

            notifyPort = port
            matchedIterator = iterator
            // Draining the initial iterator both reads currently attached services and arms future callbacks.
            return Self.drainRegistryIDs(from: iterator)
        }
    }

    func stop() {
        runOnWatchQueueSync {
            stopLocked()
        }
    }

    fileprivate func handleMatched(iterator: io_iterator_t) {
        let registryIDs = Self.drainRegistryIDs(from: iterator)
        guard !registryIDs.isEmpty, let handler = onMatched else { return }
        handler(registryIDs)
    }

    private func stopLocked() {
        onMatched = nil
        if matchedIterator != 0 {
            IOObjectRelease(matchedIterator)
            matchedIterator = 0
        }
        if let port = notifyPort {
            IONotificationPortSetDispatchQueue(port, nil)
            IONotificationPortDestroy(port)
            notifyPort = nil
        }
    }

    private func runOnWatchQueueSync<T>(_ body: () -> T) -> T {
        if DispatchQueue.getSpecific(key: queueKey) != nil {
            return body()
        }
        return watchQueue.sync(execute: body)
    }

    @discardableResult
    fileprivate static func drainRegistryIDs(from iterator: io_iterator_t) -> Set<UInt64> {
        var ids: Set<UInt64> = []
        while true {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            var rid: UInt64 = 0
            if IORegistryEntryGetRegistryEntryID(service, &rid) == KERN_SUCCESS, rid != 0 {
                ids.insert(rid)
            }
            IOObjectRelease(service)
        }
        return ids
    }
}

/// Neutralizes macOS native system actions (Power sleep, Vol±, TV `~`, Enter, F5, etc.)
/// strictly for Xiaomi RC001/RC003 (`VID 0x2717 / PID 0x32B8`) via Apple's `hidutil`
/// `UserKeyMapping`, automatically re-applies across Bluetooth reconnects, DriverKit
/// service creation lag, and macOS sleep/wake, and restores empty mappings on disable/exit.
public final class NativeKeyShield: @unchecked Sendable {
    public static let matchingJSON = #"{"VendorID":\#(RC003HardwareSpec.vendorID),"ProductID":\#(RC003HardwareSpec.productID)}"#
    public static let expectedSrcUsages: Set<UInt64> = Set(
        RC003HardwareSpec.allUsages.map { (UInt64(0x07) << 32) | $0 }
    )
    public static let defaultRetryDelaysSeconds: [TimeInterval] = [0.10, 0.25, 0.60, 1.20, 2.50]

    private static let freshConfirmationWindowNs: UInt64 = 250_000_000

    private static let shieldPayloadJSON: String = {
        let pairs = RC003HardwareSpec.allUsages.map { usage -> String in
            let src = (UInt64(0x07) << 32) | usage
            return #"{"HIDKeyboardModifierMappingSrc":\#(src),"HIDKeyboardModifierMappingDst":0}"#
        }.joined(separator: ",")
        return #"{"UserKeyMapping":[\#(pairs)]}"#
    }()

    private let shieldQueue = DispatchQueue(label: "keymote.shield.serial", qos: .userInitiated)
    private let queueKey = DispatchSpecificKey<UInt8>()
    private let stateLock = NSLock()

    private let commandRunner: HidutilCommandRunner
    private let serviceWatcher: HIDEventServiceWatching
    private let retryDelaysSeconds: [TimeInterval]
    private let nowNanoseconds: @Sendable () -> UInt64

    // Lock-protected mirrors for lock-free/non-blocking reads from `engineQueue`.
    private var _isEnabled = false
    private var _lastApplySucceeded = false
    private var _onStatusChanged: (@Sendable (Bool, String?) -> Void)?

    // Serialized exclusively on `shieldQueue`.
    private var desiredEnabled = false
    private var deviceConnected = false
    private var generation: UInt64 = 0
    private var appliedRegistryIDs: Set<UInt64> = []
    private var pendingExpectedRegistryIDs: Set<UInt64> = []
    private var lastConfirmedAtNs: UInt64 = 0
    private var retryWorkItem: DispatchWorkItem?

    public init(
        commandRunner: @escaping HidutilCommandRunner = NativeKeyShield.runHidutil,
        serviceWatcher: HIDEventServiceWatching? = nil,
        retryDelaysSeconds: [TimeInterval] = NativeKeyShield.defaultRetryDelaysSeconds,
        nowNanoseconds: @escaping @Sendable () -> UInt64 = MonotonicClock.nowNanoseconds
    ) {
        self.commandRunner = commandRunner
        self.serviceWatcher = serviceWatcher ?? NativeKeyShieldIOKitWatcher()
        self.retryDelaysSeconds = retryDelaysSeconds
        self.nowNanoseconds = nowNanoseconds
        shieldQueue.setSpecific(key: queueKey, value: 1)
    }

    deinit {
        serviceWatcher.stop()
        runOnShieldQueueSync {
            cancelRetryLocked()
        }
    }

    /// True when the shield is enabled and the latest `hidutil` operation succeeded.
    public var isActive: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _isEnabled && _lastApplySucceeded
    }

    /// True whenever the shield is logically enabled (including while waiting for RC003 to reconnect).
    public var isEnabled: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _isEnabled
    }

    /// Optional callback invoked when an asynchronous reapply/retry/repair updates shield health.
    /// `detail` is non-nil when an error occurred.
    public var onStatusChanged: (@Sendable (Bool, String?) -> Void)? {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return _onStatusChanged
        }
        set {
            stateLock.lock()
            _onStatusChanged = newValue
            stateLock.unlock()
        }
    }

    /// Enables the shield, starts watching for RC003 `IOHIDEventService` arrivals,
    /// and immediately applies `UserKeyMapping` to any currently connected service.
    @discardableResult
    public func enable() -> (ok: Bool, detail: String) {
        runOnShieldQueueSync {
            desiredEnabled = true
            generation &+= 1
            let gen = generation
            cancelRetryLocked()
            appliedRegistryIDs.removeAll()
            pendingExpectedRegistryIDs.removeAll()
            lastConfirmedAtNs = 0
            setMirrors(enabled: true, lastApplySucceeded: true)

            let initialRegistryIDs = serviceWatcher.start { [weak self] matchedIDs in
                guard let self else { return }
                self.shieldQueue.async {
                    self.handleEventServicesMatchedLocked(matchedIDs)
                }
            }

            let allowRetry = !initialRegistryIDs.isEmpty || deviceConnected
            let result = applyMappingLocked(
                expectedRegistryIDs: initialRegistryIDs,
                allowRetryIfUnconfirmed: allowRetry,
                generation: gen
            )
            setMirrors(enabled: true, lastApplySucceeded: result.ok)
            return result
        }
    }

    /// Disables the shield, stops IOKit watching, cancels pending retries,
    /// and synchronously restores empty `UserKeyMapping` (`[]`).
    @discardableResult
    public func disable() -> (ok: Bool, detail: String) {
        runOnShieldQueueSync {
            let wasEnabled = desiredEnabled
            desiredEnabled = false
            generation &+= 1
            cancelRetryLocked()
            serviceWatcher.stop()
            appliedRegistryIDs.removeAll()
            pendingExpectedRegistryIDs.removeAll()
            lastConfirmedAtNs = 0
            setMirrors(enabled: false, lastApplySucceeded: false)

            guard wasEnabled else { return (true, L10n.tr("shield.inactive")) }
            let res = commandRunner([
                "property", "--matching", Self.matchingJSON, "--set", #"{"UserKeyMapping":[]}"#,
            ])
            if res.status == 0 {
                return (true, L10n.tr("shield.restoredNative"))
            }
            return (
                false,
                L10n.tr("shield.restoreFailed", res.status, res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
            )
        }
    }

    /// Called by `KeymoteRuntime` whenever `RC003HIDSource` matches a connected remote.
    public func handleDeviceConnected() {
        shieldQueue.async { [weak self] in
            guard let self else { return }
            self.deviceConnected = true
            guard self.desiredEnabled else { return }

            let now = self.nowNanoseconds()
            let recentlyConfirmed = !self.appliedRegistryIDs.isEmpty
                && self.lastConfirmedAtNs > 0
                && now >= self.lastConfirmedAtNs
                && (now - self.lastConfirmedAtNs) <= Self.freshConfirmationWindowNs
            if recentlyConfirmed && self.retryWorkItem == nil {
                return
            }

            self.triggerReapplyLocked(expectedRegistryIDs: [], force: true, allowRetryIfUnconfirmed: true)
        }
    }

    /// Called by `KeymoteRuntime` when all RC003 HID devices disconnect.
    /// Keeps the shield enabled and armed for the next reconnection, while clearing stale per-service state.
    public func handleDeviceDisconnected() {
        shieldQueue.async { [weak self] in
            guard let self else { return }
            self.deviceConnected = false
            self.appliedRegistryIDs.removeAll()
            self.pendingExpectedRegistryIDs.removeAll()
            self.lastConfirmedAtNs = 0
            self.cancelRetryLocked()
        }
    }

    /// Asynchronously re-applies `UserKeyMapping` if the shield is currently enabled
    /// (e.g. after macOS wake from sleep, session unlock, or manual reset).
    public func reapplyIfEnabled(force: Bool = true) {
        shieldQueue.async { [weak self] in
            guard let self, self.desiredEnabled else { return }
            self.triggerReapplyLocked(
                expectedRegistryIDs: [],
                force: force,
                allowRetryIfUnconfirmed: true
            )
        }
    }

    /// Lightweight background self-heal: inspects `hidutil --get UserKeyMapping` and re-applies
    /// only if a connected RC003 service lost its mapping (e.g. after `hidd` restart or System Settings change).
    public func verifyAndRepairIfNeeded() {
        shieldQueue.async { [weak self] in
            guard let self, self.desiredEnabled else { return }
            guard self.retryWorkItem == nil else { return }

            let res = self.commandRunner([
                "property", "--matching", Self.matchingJSON, "--get", "UserKeyMapping",
            ])
            if res.status != 0 {
                let detail = L10n.tr("shield.checkFailed", res.status, res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
                self.setMirrors(enabled: true, lastApplySucceeded: false)
                self.notifyStatus(active: false, detail: detail)
                return
            }

            let report = HidutilMappingReport.parse(
                stdout: res.stdout,
                expectedSrcUsages: Self.expectedSrcUsages
            )
            if report.allServicesShielded {
                self.appliedRegistryIDs = Set(report.services.keys)
                self.lastConfirmedAtNs = self.nowNanoseconds()
                self.setMirrors(enabled: true, lastApplySucceeded: true)
                self.notifyStatus(active: true, detail: nil)
                return
            }

            if report.hasAnyService {
                self.triggerReapplyLocked(
                    expectedRegistryIDs: Set(report.services.keys),
                    force: true,
                    allowRetryIfUnconfirmed: true
                )
            } else if self.deviceConnected {
                self.triggerReapplyLocked(
                    expectedRegistryIDs: [],
                    force: true,
                    allowRetryIfUnconfirmed: true
                )
            }
        }
    }

    /// Synchronously drains queued work on `shieldQueue` (useful for deterministic unit tests).
    internal func flushPendingOperationsForTesting() {
        runOnShieldQueueSync {}
    }

    // MARK: - Internal Serialized Operations (always on `shieldQueue`)

    private func handleEventServicesMatchedLocked(_ matchedIDs: Set<UInt64>) {
        guard desiredEnabled, !matchedIDs.isEmpty else { return }

        // If every matched RegistryID was already freshly confirmed, skip duplicate subprocess spawn.
        if matchedIDs.isSubset(of: appliedRegistryIDs) && retryWorkItem == nil {
            return
        }

        triggerReapplyLocked(
            expectedRegistryIDs: matchedIDs,
            force: false,
            allowRetryIfUnconfirmed: true
        )
    }

    private func triggerReapplyLocked(
        expectedRegistryIDs: Set<UInt64>,
        force: Bool,
        allowRetryIfUnconfirmed: Bool
    ) {
        guard desiredEnabled else { return }
        if force {
            appliedRegistryIDs.removeAll()
            pendingExpectedRegistryIDs.removeAll()
            lastConfirmedAtNs = 0
        }
        generation &+= 1
        let gen = generation
        cancelRetryLocked()

        let effectiveExpected = expectedRegistryIDs.isEmpty ? pendingExpectedRegistryIDs : expectedRegistryIDs
        let result = applyMappingLocked(
            expectedRegistryIDs: effectiveExpected,
            allowRetryIfUnconfirmed: allowRetryIfUnconfirmed,
            generation: gen
        )
        setMirrors(enabled: true, lastApplySucceeded: result.ok)
        notifyStatus(active: result.ok, detail: result.ok ? nil : result.detail)
    }

    private func applyMappingLocked(
        expectedRegistryIDs: Set<UInt64>,
        allowRetryIfUnconfirmed: Bool,
        generation gen: UInt64,
        retryIndex: Int = 0
    ) -> (ok: Bool, detail: String) {
        let res = commandRunner([
            "property", "--matching", Self.matchingJSON, "--set", Self.shieldPayloadJSON,
        ])
        guard res.status == 0 else {
            let detail = L10n.tr("shield.applyFailed", res.status, res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
            if allowRetryIfUnconfirmed {
                pendingExpectedRegistryIDs = expectedRegistryIDs
                scheduleRetryLocked(expectedRegistryIDs: expectedRegistryIDs, generation: gen, retryIndex: retryIndex)
            }
            return (false, detail)
        }

        let report = HidutilMappingReport.parse(
            stdout: res.stdout,
            expectedSrcUsages: Self.expectedSrcUsages
        )
        let shieldedIDs = Set(report.services.compactMap { $0.value ? $0.key : nil })
        if !shieldedIDs.isEmpty {
            appliedRegistryIDs.formUnion(shieldedIDs)
        }

        let confirmed: Bool
        if !expectedRegistryIDs.isEmpty {
            confirmed = report.allServicesShielded && report.areAllShielded(expectedRegistryIDs)
        } else {
            confirmed = report.allServicesShielded
        }

        if confirmed {
            pendingExpectedRegistryIDs.removeAll()
            lastConfirmedAtNs = nowNanoseconds()
            cancelRetryLocked()
            return (true, L10n.tr("shield.active"))
        }

        if allowRetryIfUnconfirmed {
            pendingExpectedRegistryIDs = expectedRegistryIDs
            scheduleRetryLocked(expectedRegistryIDs: expectedRegistryIDs, generation: gen, retryIndex: retryIndex)
        }

        if report.hasAnyService {
            return (true, L10n.tr("shield.verifying"))
        }
        return (true, L10n.tr("shield.armed"))
    }

    private func scheduleRetryLocked(
        expectedRegistryIDs: Set<UInt64>,
        generation gen: UInt64,
        retryIndex: Int
    ) {
        cancelRetryLocked()
        guard desiredEnabled, retryIndex < retryDelaysSeconds.count else {
            pendingExpectedRegistryIDs.removeAll()
            return
        }

        let delay = retryDelaysSeconds[retryIndex]
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.retryWorkItem = nil
            guard self.desiredEnabled, self.generation == gen else { return }

            let result = self.applyMappingLocked(
                expectedRegistryIDs: expectedRegistryIDs,
                allowRetryIfUnconfirmed: true,
                generation: gen,
                retryIndex: retryIndex + 1
            )
            self.setMirrors(enabled: true, lastApplySucceeded: result.ok)
            self.notifyStatus(active: result.ok, detail: result.ok ? nil : result.detail)
        }
        retryWorkItem = item
        shieldQueue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func cancelRetryLocked() {
        retryWorkItem?.cancel()
        retryWorkItem = nil
    }

    private func setMirrors(enabled: Bool, lastApplySucceeded: Bool) {
        stateLock.lock()
        _isEnabled = enabled
        _lastApplySucceeded = lastApplySucceeded
        stateLock.unlock()
    }

    private func notifyStatus(active: Bool, detail: String?) {
        let handler = onStatusChanged
        handler?(active, detail)
    }

    private func runOnShieldQueueSync<T>(_ body: () -> T) -> T {
        if DispatchQueue.getSpecific(key: queueKey) != nil {
            return body()
        }
        return shieldQueue.sync(execute: body)
    }

    public static func runHidutil(_ arguments: [String]) -> HidutilCommandResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        proc.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        do {
            try proc.run()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let out = String(data: outData, encoding: .utf8) ?? ""
            let err = String(data: errData, encoding: .utf8) ?? ""
            return HidutilCommandResult(status: proc.terminationStatus, stdout: out, stderr: err)
        } catch {
            return HidutilCommandResult(status: -1, stdout: "", stderr: error.localizedDescription)
        }
    }
}
