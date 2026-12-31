import AppKit
import Foundation
import KeymoteCore
import KeymoteMac
import SwiftUI

/// Manages the built-in native macOS `⌘Tab` interactive App Switcher tool (`ToolID.appSwitcher`).
/// Holds `⌘` open while macOS Dock displays the native App Switcher bar, translates remote navigation
/// (`←/→/↑/↓/音±/菜单`) with smooth hold-repeat, confirms on `OK`, hides on `Home`, and guarantees
/// clean `Esc + release ⌘` cancellation on `Back`, `Power`, 30s idle timeout, disconnect, or reset.
final class AppSwitcherController: ToolRouter, @unchecked Sendable {
    private let runtime: KeymoteRuntime
    @MainActor private var config: AppSwitcherConfig
    @MainActor private var engine: AppSwitcherEngine?
    @MainActor private var repeatTimer: DispatchSourceTimer?
    @MainActor private var hintPanel: NSPanel?

    @MainActor
    init(runtime: KeymoteRuntime, config: AppSwitcherConfig = .rc003Default()) {
        self.runtime = runtime
        self.config = config
    }

    // MARK: - ToolRouter (called from runtime engine queue)

    func openTool(id: ToolID) {
        guard id == .appSwitcher else { return }
        DispatchQueue.main.async { [weak self] in
            self?.openOnMain()
        }
    }

    func closeTool(id: ToolID) {
        guard id == .appSwitcher else { return }
        DispatchQueue.main.async { [weak self] in
            self?.closeOnMain()
        }
    }

    func handleToolKeyEdge(toolID: ToolID, edge: PhysicalKeyEdge) {
        guard toolID == .appSwitcher else { return }
        DispatchQueue.main.async { [weak self] in
            self?.handleKeyEdgeOnMain(edge)
        }
    }

    func updateToolConfigs(
        gridPointer: GridPointerConfig,
        virtualKeyboard: VirtualKeyboardConfig,
        toolPalette: ToolPaletteConfig,
        appSwitcher: AppSwitcherConfig
    ) {
        DispatchQueue.main.async { [weak self] in
            self?.config = appSwitcher
        }
    }

    // MARK: - Main-Actor Lifecycle & Input Handling

    @MainActor
    private func openOnMain() {
        cancelRepeatTimer()
        var eng = AppSwitcherEngine(config: config)
        let effects = eng.begin()
        engine = eng
        executeEffects(effects)
        showHintPill()
    }

    @MainActor
    private func closeOnMain() {
        guard var eng = engine else {
            cancelRepeatTimer()
            hideHintPill()
            return
        }
        let effects = eng.cancelExternal()
        engine = nil
        executeEffects(effects)
        cancelRepeatTimer()
        hideHintPill()
    }

    @MainActor
    private func handleKeyEdgeOnMain(_ edge: PhysicalKeyEdge) {
        guard var eng = engine else { return }
        let effects = eng.handleKeyEdge(edge)
        if eng.isDone {
            engine = nil
            executeEffects(effects)
            cancelRepeatTimer()
            hideHintPill()
            runtime.closeActiveTool()
        } else {
            engine = eng
            executeEffects(effects)
        }
    }

    @MainActor
    private func executeEffects(_ effects: [AppSwitcherEffect]) {
        for effect in effects {
            switch effect {
            case .beginSession:
                runtime.beginAppSwitcherSession()
            case .step(let dir):
                runtime.stepAppSwitcherSession(forward: dir == .next)
            case .hideSelected:
                runtime.hideAppSwitcherSelection()
            case .commit:
                runtime.commitAppSwitcherSession()
            case .cancel:
                runtime.cancelAppSwitcherSession()
            case .scheduleRepeat(let fireAtNs):
                scheduleRepeatTimer(fireAtNs: fireAtNs)
            case .cancelRepeat:
                cancelRepeatTimer()
            }
        }
    }

    @MainActor
    private func scheduleRepeatTimer(fireAtNs: UInt64) {
        cancelRepeatTimer()
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        timer.schedule(deadline: DispatchTime(uptimeNanoseconds: fireAtNs), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.repeatTimer = nil
            guard var eng = self.engine else { return }
            let effects = eng.handleRepeatTimerFired(atNs: MonotonicClock.nowNanoseconds())
            self.engine = eng
            self.executeEffects(effects)
        }
        repeatTimer = timer
        timer.resume()
    }

    @MainActor
    private func cancelRepeatTimer() {
        repeatTimer?.cancel()
        repeatTimer = nil
    }

    // MARK: - Minimal Non-Activating Bottom Hint Pill

    @MainActor
    private func showHintPill() {
        let pillView = AppSwitcherHintPillView(title: config.displayName, icon: config.resolvedIcon)
        let panel: NSPanel
        if let existing = hintPanel {
            existing.contentView = NSHostingView(rootView: pillView)
            panel = existing
        } else {
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 600, height: 46),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isFloatingPanel = true
            p.level = .statusBar
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            p.contentView = NSHostingView(rootView: pillView)
            hintPanel = p
            panel = p
        }

        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouseLoc, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first

        if let visibleFrame = screen?.visibleFrame {
            let shadowPad = KM.Layout.shadowCanvasPad
            let pillHeightBudget: CGFloat = 36
            let size = NSSize(
                width: 620 + shadowPad * 2,
                height: pillHeightBudget + shadowPad * 2
            )
            let x = visibleFrame.midX - size.width / 2
            let y = visibleFrame.minY + KM.Layout.screenEdge - shadowPad
            panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        }
        panel.orderFrontRegardless()
    }

    @MainActor
    private func hideHintPill() {
        hintPanel?.orderOut(nil)
    }
}

private struct AppSwitcherHintPillView: View {
    let title: String
    let icon: String

    var body: some View {
        HStack(spacing: KM.Space.sm) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(KM.Overlay.inkPrimary)

            Text(title)
                .font(KM.TypeScale.body(.semibold))
                .foregroundStyle(KM.Overlay.inkPrimary)
                .lineLimit(1)
                .fixedSize()

            Rectangle()
                .fill(KM.Overlay.lineSubtle)
                .frame(width: KM.Stroke.regular, height: 12)

            RC003LegendSegment([.left, .right], label: L10n.tr("switcher.pill.select"), iconSize: 12, font: KM.TypeScale.label(.regular))
            RC003LegendDot()
            RC003LegendSegment([.ok], label: L10n.tr("switcher.pill.confirm"), iconSize: 12, font: KM.TypeScale.label(.regular))
            RC003LegendDot()
            RC003LegendSegment([.back], label: L10n.tr("switcher.pill.cancel"), iconSize: 12, font: KM.TypeScale.label(.regular))
            RC003LegendDot()
            RC003LegendSegment([.home], label: L10n.tr("switcher.pill.hide"), iconSize: 12, font: KM.TypeScale.label(.regular))
        }
        .fixedSize()
        .padding(.horizontal, KM.Layout.chromeBarPadX)
        .padding(.vertical, KM.Layout.chromeBarPadY)
        .background(
            RoundedRectangle(cornerRadius: KM.Layout.chromeBarRadius, style: .continuous)
                .fill(KM.Overlay.surfaceBase)
                .shadow(
                    color: KM.Shadow.panelColor,
                    radius: KM.Shadow.panelRadius,
                    y: KM.Shadow.panelY
                )
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Layout.chromeBarRadius, style: .continuous)
                        .strokeBorder(KM.Overlay.lineDefault, lineWidth: KM.Stroke.regular)
                )
        )
        .padding(KM.Layout.shadowCanvasPad)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}
