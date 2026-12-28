import AppKit
import ApplicationServices
import CoreBluetooth
import Foundation
import IOKit.hid

public enum BluetoothPermissionStatus: String, Equatable, Hashable, Sendable {
    case notDetermined
    case authorized
    case denied
    case restricted

    public var isAuthorized: Bool {
        self == .authorized
    }
}

public struct PermissionSnapshot: Equatable, Sendable {
    public let inputMonitoring: Bool
    public let accessibility: Bool
    public let bluetooth: BluetoothPermissionStatus

    public init(
        inputMonitoring: Bool,
        accessibility: Bool,
        bluetooth: BluetoothPermissionStatus = .notDetermined
    ) {
        self.inputMonitoring = inputMonitoring
        self.accessibility = accessibility
        self.bluetooth = bluetooth
    }

    public var allGranted: Bool {
        inputMonitoring && accessibility
    }
}

public enum SystemSettingsPane: Sendable {
    case inputMonitoring
    case accessibility
    case bluetooth

    var urlString: String {
        switch self {
        case .inputMonitoring:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        case .accessibility:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        case .bluetooth:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"
        }
    }
}

public enum Permissions {
    public static func currentSnapshot() -> PermissionSnapshot {
        PermissionSnapshot(
            inputMonitoring: hasInputMonitoring(),
            accessibility: hasAccessibility(),
            bluetooth: bluetoothStatus()
        )
    }

    public static func bluetoothStatus() -> BluetoothPermissionStatus {
        switch CBManager.authorization {
        case .allowedAlways: return .authorized
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .notDetermined
        }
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
