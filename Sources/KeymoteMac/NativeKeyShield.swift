import Foundation
import KeymoteCore

/// Neutralizes macOS native system actions (Power sleep, Vol±, TV `~`, Enter, F5, etc.)
/// strictly for Xiaomi RC001/RC003 (`VID 0x2717 / PID 0x32B8`) via Apple's `hidutil`
/// `UserKeyMapping`, and restores clean empty mappings on disable or app exit.
public final class NativeKeyShield: @unchecked Sendable {
    private let lock = NSLock()
    private var isApplied = false

    private static let matchingJSON = #"{"VendorID":\#(RC003HardwareSpec.vendorID),"ProductID":\#(RC003HardwareSpec.productID)}"#

    public init() {}

    public var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isApplied
    }

    @discardableResult
    public func enable() -> (ok: Bool, detail: String) {
        lock.lock()
        if isApplied {
            lock.unlock()
            return (true, "已屏蔽 RC003 原生按键")
        }
        lock.unlock()

        let pairs = RC003HardwareSpec.allUsages.map { usage -> String in
            let src = (UInt64(0x07) << 32) | usage
            return #"{"HIDKeyboardModifierMappingSrc":\#(src),"HIDKeyboardModifierMappingDst":0}"#
        }.joined(separator: ",")
        let payload = #"{"UserKeyMapping":[\#(pairs)]}"#

        let res = runHidutil(["property", "--matching", Self.matchingJSON, "--set", payload])
        if res.status == 0 {
            lock.lock()
            isApplied = true
            lock.unlock()
            return (true, "已屏蔽 RC003 原生系统按键（退出自动恢复）")
        }
        return (false, "hidutil 屏蔽失败 (code \(res.status)): \(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
    }

    @discardableResult
    public func disable() -> (ok: Bool, detail: String) {
        lock.lock()
        let wasApplied = isApplied
        isApplied = false
        lock.unlock()

        guard wasApplied else { return (true, "未启用屏蔽") }
        let res = runHidutil(["property", "--matching", Self.matchingJSON, "--set", #"{"UserKeyMapping":[]}"#])
        if res.status == 0 {
            return (true, "已恢复 RC003 原生按键映射")
        }
        return (false, "hidutil 恢复失败 (code \(res.status)): \(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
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
