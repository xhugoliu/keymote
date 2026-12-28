import Foundation
import Testing
@testable import KeymoteCore
@testable import KeymoteMac

private final class FakeHIDEventServiceWatcher: HIDEventServiceWatching, @unchecked Sendable {
    private let lock = NSLock()
    private var initialIDs: Set<UInt64>
    private var handler: (@Sendable (Set<UInt64>) -> Void)?
    private(set) var startCount = 0
    private(set) var stopCount = 0

    init(initialIDs: Set<UInt64> = []) {
        self.initialIDs = initialIDs
    }

    @discardableResult
    func start(onMatched: @escaping @Sendable (Set<UInt64>) -> Void) -> Set<UInt64> {
        lock.lock()
        defer { lock.unlock() }
        startCount += 1
        handler = onMatched
        return initialIDs
    }

    func stop() {
        lock.lock()
        defer { lock.unlock() }
        stopCount += 1
        handler = nil
    }

    func emitMatched(_ ids: Set<UInt64>) {
        lock.lock()
        let cb = handler
        lock.unlock()
        cb?(ids)
    }
}

private final class FakeKeyEventSource: KeyEventSource, @unchecked Sendable {
    var onKeyEdges: (@Sendable ([PhysicalKeyEdge]) -> Void)?
    var onConnectionChanged: (@Sendable (RC003DeviceInfo?) -> Void)?
    var onStatusMessage: (@Sendable (String) -> Void)?

    func start() {}
    func stop() {}

    func simulateConnect(_ info: RC003DeviceInfo) {
        onConnectionChanged?(info)
    }

    func simulateDisconnect() {
        onConnectionChanged?(nil)
    }
}

private final class FakeHidutilHost: @unchecked Sendable {
    private let lock = NSLock()
    /// RegistryID -> current UserKeyMapping (`nil` means `(null)`).
    private var serviceMappings: [UInt64: [UInt64: UInt64]?] = [:]
    private(set) var invocations: [[String]] = []
    private var nextSetHook: ((inout [UInt64: [UInt64: UInt64]?]) -> Void)?

    init(services: [UInt64: [UInt64: UInt64]?] = [:]) {
        self.serviceMappings = services
    }

    func setServices(_ services: [UInt64: [UInt64: UInt64]?]) {
        lock.lock()
        serviceMappings = services
        lock.unlock()
    }

    func setNextSetHook(_ hook: @escaping (inout [UInt64: [UInt64: UInt64]?]) -> Void) {
        lock.lock()
        nextSetHook = hook
        lock.unlock()
    }

    var setCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return invocations.filter { $0.contains("--set") }.count
    }

    var getCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return invocations.filter { $0.contains("--get") }.count
    }

    func currentMapping(for registryID: UInt64) -> [UInt64: UInt64]? {
        lock.lock()
        defer { lock.unlock() }
        return serviceMappings[registryID] ?? nil
    }

    func isFullyShielded(_ registryID: UInt64) -> Bool {
        guard let map = currentMapping(for: registryID) else { return false }
        return NativeKeyShield.expectedSrcUsages.allSatisfy { map[$0] == 0 }
    }

    func run(_ args: [String]) -> HidutilCommandResult {
        lock.lock()
        invocations.append(args)

        if let setIdx = args.firstIndex(of: "--set"), setIdx + 1 < args.count {
            if let hook = nextSetHook {
                nextSetHook = nil
                hook(&serviceMappings)
            }
            let payload = args[setIdx + 1]
            let parsedMap = Self.parseSetPayload(payload)
            for rid in serviceMappings.keys {
                serviceMappings[rid] = parsedMap
            }
            let stdout = Self.formatOutput(serviceMappings)
            lock.unlock()
            return HidutilCommandResult(status: 0, stdout: stdout, stderr: "")
        }

        if args.contains("--get") {
            let stdout = Self.formatOutput(serviceMappings)
            lock.unlock()
            return HidutilCommandResult(status: 0, stdout: stdout, stderr: "")
        }

        lock.unlock()
        return HidutilCommandResult(status: 0, stdout: "", stderr: "")
    }

    static func fullShieldMapping() -> [UInt64: UInt64] {
        Dictionary(uniqueKeysWithValues: NativeKeyShield.expectedSrcUsages.map { ($0, UInt64(0)) })
    }

    static func formatOutput(_ services: [UInt64: [UInt64: UInt64]?]) -> String {
        guard !services.isEmpty else { return "" }
        var lines = ["RegistryID  Key                   Value"]
        for rid in services.keys.sorted() {
            let ridHex = String(rid, radix: 16)
            guard let mapping = services[rid] ?? nil else {
                lines.append("\(ridHex)   UserKeyMapping   (null)")
                continue
            }
            if mapping.isEmpty {
                lines.append("\(ridHex)   UserKeyMapping   (")
                lines.append(")")
                continue
            }
            lines.append("\(ridHex)   UserKeyMapping   (")
            let sortedPairs = mapping.sorted { $0.key < $1.key }
            for (idx, pair) in sortedPairs.enumerated() {
                let comma = idx + 1 < sortedPairs.count ? "," : ""
                lines.append("        {")
                lines.append("        HIDKeyboardModifierMappingDst = \(pair.value);")
                lines.append("        HIDKeyboardModifierMappingSrc = \(pair.key);")
                lines.append("    }\(comma)")
            }
            lines.append(")")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func parseSetPayload(_ json: String) -> [UInt64: UInt64] {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["UserKeyMapping"] as? [[String: Any]] else {
            return [:]
        }
        var map: [UInt64: UInt64] = [:]
        for item in list {
            if let src = (item["HIDKeyboardModifierMappingSrc"] as? NSNumber)?.uint64Value,
               let dst = (item["HIDKeyboardModifierMappingDst"] as? NSNumber)?.uint64Value {
                map[src] = dst
            }
        }
        return map
    }
}

private final class ManualClock: @unchecked Sendable {
    private let lock = NSLock()
    private var currentNs: UInt64

    init(startNs: UInt64 = 1_000_000_000) {
        self.currentNs = startNs
    }

    func now() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return currentNs
    }

    func advance(byNs delta: UInt64) {
        lock.lock()
        currentNs &+= delta
        lock.unlock()
    }
}

@Suite("NativeKeyShield 断连重连与 hidutil 校验")
struct NativeKeyShieldTests {
    @Test("HidutilMappingReport 精确识别空输出、(null)、空数组、完整 13 键与混合多服务")
    func parsesHidutilOutputsAccurately() {
        let expected = NativeKeyShield.expectedSrcUsages

        let empty = HidutilMappingReport.parse(stdout: "", expectedSrcUsages: expected)
        #expect(!empty.hasAnyService)
        #expect(!empty.allServicesShielded)

        let nullOut = """
        RegistryID  Key                   Value
        100023938   UserKeyMapping   (null)
        """
        let nullReport = HidutilMappingReport.parse(stdout: nullOut, expectedSrcUsages: expected)
        #expect(nullReport.services == [0x100023938: false])
        #expect(!nullReport.allServicesShielded)

        let emptyArrayOut = """
        RegistryID  Key                   Value
        100023938   UserKeyMapping   (
        )
        """
        let emptyArrayReport = HidutilMappingReport.parse(stdout: emptyArrayOut, expectedSrcUsages: expected)
        #expect(emptyArrayReport.services == [0x100023938: false])
        #expect(!emptyArrayReport.allServicesShielded)

        let fullOut = FakeHidutilHost.formatOutput([0x100023938: FakeHidutilHost.fullShieldMapping()])
        let fullReport = HidutilMappingReport.parse(stdout: fullOut, expectedSrcUsages: expected)
        #expect(fullReport.services == [0x100023938: true])
        #expect(fullReport.allServicesShielded)
        #expect(fullReport.areAllShielded([0x100023938]))

        // Missing one usage or remapped to non-zero dst should NOT count as shielded
        var partial = FakeHidutilHost.fullShieldMapping()
        let firstKey = partial.keys.first!
        partial[firstKey] = 0x700000004
        let partialOut = FakeHidutilHost.formatOutput([0x100023938: partial])
        let partialReport = HidutilMappingReport.parse(stdout: partialOut, expectedSrcUsages: expected)
        #expect(partialReport.services == [0x100023938: false])
        #expect(!partialReport.allServicesShielded)

        // Two services: one mapped, newly reconnected one still (null)
        let mixedOut = FakeHidutilHost.formatOutput([
            0x100023938: FakeHidutilHost.fullShieldMapping(),
            0x100025555: nil,
        ])
        let mixedReport = HidutilMappingReport.parse(stdout: mixedOut, expectedSrcUsages: expected)
        #expect(mixedReport.services == [0x100023938: true, 0x100025555: false])
        #expect(!mixedReport.allServicesShielded)
    }

    @Test("先启动 App 后连接遥控器：首次 enable 无设备时不锁死，连接后自动补齐屏蔽")
    func appliesWhenRemoteConnectsAfterLaunch() {
        let host = FakeHidutilHost(services: [:])
        let watcher = FakeHIDEventServiceWatcher(initialIDs: [])
        let shield = NativeKeyShield(
            commandRunner: host.run,
            serviceWatcher: watcher,
            retryDelaysSeconds: [0.01, 0.02]
        )

        let enableRes = shield.enable()
        #expect(enableRes.ok)
        #expect(shield.isActive)
        #expect(watcher.startCount == 1)

        // Remote wakes up later and publishes new AppleUserHIDEventService
        host.setServices([0x100024100: nil])
        watcher.emitMatched([0x100024100])
        shield.flushPendingOperationsForTesting()

        #expect(host.isFullyShielded(0x100024100))

        let disableRes = shield.disable()
        #expect(disableRes.ok)
        #expect(!shield.isActive)
        #expect(watcher.stopCount == 1)
        #expect(host.currentMapping(for: 0x100024100)?.isEmpty == true)
    }

    @Test("蓝牙断联再自动重连（新 RegistryID）：自动对新服务重新写入 13 键屏蔽")
    func reappliesShieldAfterBluetoothDisconnectAndReconnect() {
        let clock = ManualClock()
        let host = FakeHidutilHost(services: [0x100023938: nil])
        let watcher = FakeHIDEventServiceWatcher(initialIDs: [0x100023938])
        let shield = NativeKeyShield(
            commandRunner: host.run,
            serviceWatcher: watcher,
            retryDelaysSeconds: [0.01, 0.02],
            nowNanoseconds: clock.now
        )

        #expect(shield.enable().ok)
        #expect(host.isFullyShielded(0x100023938))

        // Walk out of BLE range -> service torn down
        host.setServices([:])
        shield.handleDeviceDisconnected()
        shield.flushPendingOperationsForTesting()

        // Walk back -> macOS creates brand-new AppleUserHIDEventService with UserKeyMapping = (null)
        clock.advance(byNs: 5_000_000_000)
        host.setServices([0x100025555: nil])
        shield.handleDeviceConnected()
        watcher.emitMatched([0x100025555])
        shield.flushPendingOperationsForTesting()

        #expect(host.isFullyShielded(0x100025555))
        #expect(shield.isActive)

        #expect(shield.disable().ok)
        #expect(host.currentMapping(for: 0x100025555)?.isEmpty == true)
    }

    @Test("DriverKit / hidd 注册延迟竞态：首次 --set 未命中新服务时自动重试并在就绪后停止")
    func retriesThroughHiddRegistrationLagAndStopsOnceConfirmed() async throws {
        let host = FakeHidutilHost(services: [:])
        let watcher = FakeHIDEventServiceWatcher(initialIDs: [])
        let shield = NativeKeyShield(
            commandRunner: host.run,
            serviceWatcher: watcher,
            retryDelaysSeconds: [0.015, 0.03, 0.06]
        )

        #expect(shield.enable().ok)

        // IOHIDManager / IORegistry matches 0x100026666, but hidd hasn't registered it yet on the first --set.
        watcher.emitMatched([0x100026666])
        shield.flushPendingOperationsForTesting()
        #expect(!host.isFullyShielded(0x100026666))

        // hidd registers 0x100026666 shortly after; the scheduled retry should apply & stop.
        host.setServices([0x100026666: nil])
        try await Task.sleep(nanoseconds: 80_000_000)
        shield.flushPendingOperationsForTesting()

        #expect(host.isFullyShielded(0x100026666))
        let countAfterConfirm = host.setCallCount

        // Wait past remaining retry window to verify retries stopped once confirmed.
        try await Task.sleep(nanoseconds: 100_000_000)
        shield.flushPendingOperationsForTesting()
        #expect(host.setCallCount == countAfterConfirm)

        #expect(shield.disable().ok)
    }

    @Test("verifyAndRepairIfNeeded：正常时跳过写入，外部清空为 (null) 时自动修复")
    func verifyAndRepairSkipsWhenHealthyAndRepairsWhenCleared() {
        let host = FakeHidutilHost(services: [0x100023938: nil])
        let watcher = FakeHIDEventServiceWatcher(initialIDs: [0x100023938])
        let shield = NativeKeyShield(
            commandRunner: host.run,
            serviceWatcher: watcher,
            retryDelaysSeconds: [0.01]
        )

        #expect(shield.enable().ok)
        let setsAfterEnable = host.setCallCount

        // Still intact -> --get confirms healthy, no extra --set call
        shield.verifyAndRepairIfNeeded()
        shield.flushPendingOperationsForTesting()
        #expect(host.getCallCount == 1)
        #expect(host.setCallCount == setsAfterEnable)

        // Simulate hidd reset / System Settings wiping UserKeyMapping back to (null)
        host.setServices([0x100023938: nil])
        shield.verifyAndRepairIfNeeded()
        shield.flushPendingOperationsForTesting()
        #expect(host.getCallCount == 2)
        #expect(host.setCallCount == setsAfterEnable + 1)
        #expect(host.isFullyShielded(0x100023938))

        #expect(shield.disable().ok)
    }

    @Test("disable 后取消待执行重试且不再响应重连事件")
    func disableCancelsRetriesAndIgnoresLaterReconnects() async throws {
        let host = FakeHidutilHost(services: [:])
        let watcher = FakeHIDEventServiceWatcher(initialIDs: [])
        let shield = NativeKeyShield(
            commandRunner: host.run,
            serviceWatcher: watcher,
            retryDelaysSeconds: [0.04, 0.08]
        )

        #expect(shield.enable().ok)
        shield.handleDeviceConnected()
        shield.flushPendingOperationsForTesting()

        // Disable while retry is pending
        #expect(shield.disable().ok)
        let setCountAfterDisable = host.setCallCount

        // Service arrives while disabled; neither retry nor handleDeviceConnected should re-shield it
        host.setServices([0x100027777: nil])
        shield.handleDeviceConnected()
        try await Task.sleep(nanoseconds: 110_000_000)
        shield.flushPendingOperationsForTesting()

        #expect(host.setCallCount == setCountAfterDisable)
        #expect(!host.isFullyShielded(0x100027777))
    }

    @Test("KeymoteRuntime 集成：蓝牙断连重连与手动复位均自动补齐原生按键屏蔽")
    func runtimeReappliesShieldOnReconnectAndReset() {
        let host = FakeHidutilHost(services: [0x100023938: nil])
        let watcher = FakeHIDEventServiceWatcher(initialIDs: [0x100023938])
        let shield = NativeKeyShield(
            commandRunner: host.run,
            serviceWatcher: watcher,
            retryDelaysSeconds: [0.01]
        )
        let fakeSource = FakeKeyEventSource()
        let runtime = KeymoteRuntime(
            keymap: DefaultKeymap.make(),
            keySource: fakeSource,
            shield: shield
        )

        runtime.start(enableShield: true)
        #expect(host.isFullyShielded(0x100023938))

        // Simulate BLE disconnect + reconnect with fresh unmapped service
        host.setServices([:])
        fakeSource.simulateDisconnect()
        runtime.flushEngineQueueForTesting()
        shield.flushPendingOperationsForTesting()

        host.setServices([0x100028888: nil])
        fakeSource.simulateConnect(RC003DeviceInfo(
            modelNumber: "RC003",
            manufacturer: "MIOM",
            firmwareRevision: "2671",
            hardwareRevision: "1",
            reportIntervalMicros: 15_000
        ))
        runtime.flushEngineQueueForTesting()
        shield.flushPendingOperationsForTesting()
        #expect(host.isFullyShielded(0x100028888))

        // Simulate external wipe + menu bar "复位" repairing shield
        host.setServices([0x100028888: nil])
        runtime.resetAll()
        runtime.flushEngineQueueForTesting()
        shield.flushPendingOperationsForTesting()
        #expect(host.isFullyShielded(0x100028888))

        runtime.stop()
        #expect(host.currentMapping(for: 0x100028888)?.isEmpty == true)
    }
}
