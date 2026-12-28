import AppKit
import Combine
import KeymoteCore
import KeymoteMac
import SwiftUI

/// Manages two non-activating, click-through overlay panels:
/// 1. `pillPanel`: minimal bottom-center status badge during layer switch flash, transient prefix, or continuous feedback.
/// 2. `overlayPanel`: Clickey-style full-screen translucent Overview (`总览`, toggled by Power long-press
///    or shown as transient prefix hint), covering the display containing the mouse cursor.
@MainActor
final class HUDWindowController {
    private let pillPanel: NSPanel
    private let overlayPanel: NSPanel
    private var cancellable: AnyCancellable?
    private var lastLayerID: LayerID?
    private var layerFlashActive: Bool = false
    private var layerFlashWorkItem: DispatchWorkItem?
    private var latestSnapshot: RuntimeStateSnapshot?

    init(viewModel: AppViewModel) {
        self.pillPanel = Self.makeNonActivatingPanel(
            rootView: LayerPillRootView(viewModel: viewModel),
            level: .statusBar
        )
        self.overlayPanel = Self.makeNonActivatingPanel(
            rootView: OverviewOverlayView(viewModel: viewModel),
            level: .screenSaver
        )

        cancellable = viewModel.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] snapshot in
                self?.handleUpdate(snapshot: snapshot)
            }
    }

    private static func makeNonActivatingPanel<Content: View>(
        rootView: Content,
        level: NSWindow.Level
    ) -> NSPanel {
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 46),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = level
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = NSHostingView(rootView: rootView)
        return p
    }

    private func handleUpdate(snapshot: RuntimeStateSnapshot) {
        latestSnapshot = snapshot

        let currentLayer = snapshot.hud.activeLayerID
        if let prev = lastLayerID, prev != currentLayer {
            layerFlashWorkItem?.cancel()
            layerFlashActive = true
            let item = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.layerFlashActive = false
                if let latest = self.latestSnapshot {
                    self.updatePanels(snapshot: latest)
                }
            }
            layerFlashWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: item)
        }
        lastLayerID = currentLayer

        updatePanels(snapshot: snapshot)
    }

    private func updatePanels(snapshot: RuntimeStateSnapshot) {
        // When an interactive Tool (e.g., Grid Pointer) has taken over the screen, keep HUD quiet.
        if snapshot.hud.activeToolID != nil {
            pillPanel.orderOut(nil)
            overlayPanel.orderOut(nil)
            return
        }

        let screen = activeMouseScreen()

        if snapshot.hud.showOverview {
            pillPanel.orderOut(nil)
            if let frame = screen?.frame {
                overlayPanel.setFrame(frame, display: true)
            }
            overlayPanel.orderFrontRegardless()
            return
        }

        overlayPanel.orderOut(nil)

        let isTransient: Bool = if case .transient = snapshot.hud.source { true } else { false }
        let showPill = layerFlashActive ||
            isTransient ||
            snapshot.hud.activeContinuousLabel != nil

        guard showPill else {
            pillPanel.orderOut(nil)
            return
        }

        if let visibleFrame = screen?.visibleFrame {
            let size = NSSize(width: 320, height: 44)
            let x = visibleFrame.midX - size.width / 2
            let y = visibleFrame.minY + 26
            pillPanel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        }
        pillPanel.orderFrontRegardless()
    }

    private func activeMouseScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }
}

private struct LayerPillRootView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        let hud = viewModel.snapshot.hud
        let showSourceBadge = hud.source.badgeText != hud.activeLayerName

        HStack(spacing: KM.Space.sm) {
            Circle()
                .fill(KM.Overlay.inkPrimary)
                .frame(width: 5, height: 5)

            Text(hud.activeLayerName)
                .font(KM.TypeScale.body(.semibold))
                .foregroundStyle(KM.Overlay.inkPrimary)
                .lineLimit(1)
                .fixedSize()

            if showSourceBadge {
                Text(hud.source.badgeText)
                    .font(KM.TypeScale.caption(.medium, mono: true))
                    .foregroundStyle(KM.Overlay.inkSecondary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                            .fill(KM.Overlay.surfaceWell)
                            .overlay(
                                RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                    .strokeBorder(KM.Overlay.lineSubtle, lineWidth: KM.Stroke.hairline)
                            )
                    )
            }

            if let activity = hud.activeContinuousLabel {
                Rectangle()
                    .fill(KM.Overlay.lineSubtle)
                    .frame(width: KM.Stroke.regular, height: 12)

                Text(activity)
                    .font(KM.TypeScale.label(.medium, mono: true))
                    .foregroundStyle(KM.Overlay.inkPrimary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .fixedSize()
        .padding(.horizontal, KM.Space.md)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                .fill(KM.Overlay.surfaceBase)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                        .strokeBorder(KM.Overlay.lineDefault, lineWidth: KM.Stroke.regular)
                )
        )
        .shadow(
            color: KM.Shadow.panelColor,
            radius: KM.Shadow.panelRadius,
            y: KM.Shadow.panelY
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
