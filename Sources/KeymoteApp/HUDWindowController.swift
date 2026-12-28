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
    private var lastVoiceNoticeSequence: UInt64 = 0
    private var voiceNoticeFlashActive: Bool = false
    private var voiceNoticeFlashWorkItem: DispatchWorkItem?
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

        let noticeSeq = snapshot.voice.noticeSequence
        if noticeSeq != lastVoiceNoticeSequence {
            lastVoiceNoticeSequence = noticeSeq
            if let notice = snapshot.voice.lastNotice, !notice.isEmpty {
                voiceNoticeFlashWorkItem?.cancel()
                voiceNoticeFlashActive = true
                let item = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.voiceNoticeFlashActive = false
                    if let latest = self.latestSnapshot {
                        self.updatePanels(snapshot: latest)
                    }
                }
                voiceNoticeFlashWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: item)
            }
        }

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
        let hasVoiceActivity = voiceNoticeFlashActive ||
            snapshot.voice.isToggleSessionActive ||
            snapshot.voice.remoteStreamElapsedSec != nil
        let showPill = layerFlashActive ||
            isTransient ||
            snapshot.hud.activeContinuousLabel != nil ||
            hasVoiceActivity

        guard showPill else {
            pillPanel.orderOut(nil)
            return
        }

        if let visibleFrame = screen?.visibleFrame {
            let size = NSSize(width: 560, height: 44)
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
        let voice = viewModel.snapshot.voice
        let showSourceBadge = hud.source.badgeText != hud.activeLayerName
        let pillActivity: (text: String, warning: Bool)? = {
            if let elapsed = voice.remoteStreamElapsedSec, voice.isPushToTalkActive {
                let remaining = max(0, ATVVProtocol.firmwareSessionCapSeconds - elapsed)
                return ("遥控器麦 \(elapsed)s / 60s", remaining <= 10)
            }
            if let activity = hud.activeContinuousLabel {
                return (activity, false)
            }
            if voice.isToggleSessionActive {
                return ("语音 · \(voice.config.selectedSource.shortLabel)", false)
            }
            if let notice = voice.lastNotice, !notice.isEmpty, voice.noticeSequence > 0 {
                let warn = notice.contains("按住") || notice.contains("上限") || notice.contains("不可用") || notice.contains("回退")
                return (notice, warn)
            }
            return nil
        }()

        HStack(spacing: KM.Space.sm) {
            Circle()
                .fill(pillActivity?.warning == true ? KM.Overlay.signalWarning : KM.Overlay.inkPrimary)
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

            if let activity = pillActivity {
                Rectangle()
                    .fill(KM.Overlay.lineSubtle)
                    .frame(width: KM.Stroke.regular, height: 12)

                Text(activity.text)
                    .font(KM.TypeScale.label(.medium, mono: true))
                    .foregroundStyle(activity.warning ? KM.Overlay.signalWarning : KM.Overlay.inkPrimary)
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
