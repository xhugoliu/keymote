import AppKit
import ApplicationServices
import Foundation
import IOKit.hid

public struct PermissionSnapshot: Equatable, Sendable {
    public let inputMonitoring: Bool
    public let accessibility: Bool

    public init(inputMonitoring: Bool, accessibility: Bool) {
        self.inputMonitoring = inputMonitoring
        self.accessibility = accessibility
    }

    public var allGranted: Bool {
        inputMonitoring && accessibility
    }
}

public enum SystemSettingsPane: Sendable {
    case inputMonitoring
    case accessibility

    var urlString: String {
        switch self {
        case .inputMonitoring:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        case .accessibility:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        }
    }
}

public enum Permissions {
    public static func currentSnapshot() -> PermissionSnapshot {
        PermissionSnapshot(
            inputMonitoring: hasInputMonitoring(),
            accessibility: hasAccessibility()
        )
    }

    public static func hasInputMonitoring() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    @discardableResult
    public static func requestInputMonitoring() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    public static func hasAccessibility() -> Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    public static func requestAccessibilityPrompt() -> Bool {
        let promptKey = "AXTrustedCheckOptionPrompt" as CFString
        let options = [promptKey: kCFBooleanTrue as Any] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    @MainActor
    public static func openSystemSettings(_ pane: SystemSettingsPane) {
        guard let url = URL(string: pane.urlString) else { return }
        NSWorkspace.shared.open(url)
    }
}
