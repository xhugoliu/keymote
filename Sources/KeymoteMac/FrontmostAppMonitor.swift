import AppKit
import Foundation

/// Observes macOS frontmost application changes for App-Aware automatic layer selection.
@MainActor
public final class FrontmostAppMonitor {
    private var observer: NSObjectProtocol?
    private let onAppChanged: @Sendable (String?) -> Void

    public init(onAppChanged: @escaping @Sendable (String?) -> Void) {
        self.onAppChanged = onAppChanged
    }

    public func start() {
        stop()
        onAppChanged(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)

        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let bundleID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            self?.onAppChanged(bundleID)
        }
    }

    public func stop() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            self.observer = nil
        }
    }
}
