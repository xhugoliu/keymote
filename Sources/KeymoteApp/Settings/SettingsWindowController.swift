import AppKit
import KeymoteCore
import SwiftUI

/// Singleton window controller for Keymote's native GUI Settings window.
/// Dynamically promotes the app to `.regular` activation policy while the Settings window is open
/// (so Keymote appears in the Dock and `⌘Tab` App Switcher), and returns cleanly to `.accessory`
/// when closed via `⌘W` or the close button without terminating the background daemon.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let appViewModel: AppViewModel
    private let settingsViewModel: SettingsViewModel
    private var window: NSWindow?

    init(appViewModel: AppViewModel) {
        self.appViewModel = appViewModel
        self.settingsViewModel = SettingsViewModel(appViewModel: appViewModel)
        super.init()
    }

    var isVisible: Bool {
        guard let window else { return false }
        return window.isVisible || window.isMiniaturized
    }

    func show(initialTab: SettingsTab? = nil, overviewTarget: OverviewTarget? = nil) {
        settingsViewModel.prepareForWindowOpen()
        if let overviewTarget {
            settingsViewModel.navigate(to: overviewTarget)
        } else if let initialTab {
            settingsViewModel.selectedTab = initialTab
            settingsViewModel.syncKeyCaptureHandler()
        }

        // Promote to regular app while Settings is open so it appears in Dock and ⌘Tab App Switcher.
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }

        if let existing = window {
            existing.deminiaturize(nil)
            existing.makeKeyAndOrderFront(nil)
            existing.makeFirstResponder(nil)
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.async { [weak existing] in
                NSApp.activate(ignoringOtherApps: true)
                existing?.makeKeyAndOrderFront(nil)
            }
            return
        }

        let contentView = SettingsRootView(viewModel: settingsViewModel)
        let hosting = NSHostingController(rootView: contentView)

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = L10n.tr("settings.windowTitle")
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.minSize = NSSize(width: 940, height: 600)
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentViewController = hosting
        win.center()
        win.setFrameAutosaveName("KeymoteSettingsWindowFrame.v2")

        self.window = win
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async { [weak win] in
            NSApp.activate(ignoringOtherApps: true)
            win?.makeKeyAndOrderFront(nil)
        }
    }

    func refreshLocalization() {
        window?.title = L10n.tr("settings.windowTitle")
        settingsViewModel.refreshLocalization()
    }

    func performUndoIfActive() -> Bool {
        guard window?.isKeyWindow == true, settingsViewModel.canUndo else { return false }
        settingsViewModel.undo()
        return true
    }

    func performRedoIfActive() -> Bool {
        guard window?.isKeyWindow == true, settingsViewModel.canRedo else { return false }
        settingsViewModel.redo()
        return true
    }

    // MARK: - NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        settingsViewModel.setWindowKey(true)
    }

    func windowDidResignKey(_ notification: Notification) {
        settingsViewModel.setWindowKey(false)
    }

    func windowWillClose(_ notification: Notification) {
        settingsViewModel.handleWindowWillClose()
        // Return to menu-bar-only `.accessory` mode once Settings closes; background engine stays alive.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isVisible else { return }
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
