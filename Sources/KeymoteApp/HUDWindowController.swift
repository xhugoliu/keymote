import AppKit
import Combine
import KeymoteCore
import KeymoteMac
import SwiftUI

@MainActor
private final class HUDPillBannerModel: ObservableObject {
    @Published var text: String?
    @Published var isWarning: Bool = false
}

/// Manages two non-activating, click-through overlay panels:
/// 1. `pillPanel`: minimal bottom-center status badge during layer switch flash, transient prefix,
///    continuous feedback, voice mic notices, or config reload/error/security notices.
/// 2. `overlayPanel`: Clickey-style full-screen translucent Overview (`总览`, toggled by Power long-press
///    or shown as transient prefix hint), covering the display containing the mouse cursor.
@MainActor
final class HUDWindowController {
    private let pillPanel: NSPanel
    private let overlayPanel: NSPanel
    private let bannerModel = HUDPillBannerModel()
    private var cancellable: AnyCancellable?
    private var lastLayerID: LayerID?
    private var lastFrontmostBundleID: String?
    private var layerFlashActive: Bool = false
    private var layerFlashWorkItem: DispatchWorkItem?
    private var lastVoiceNoticeSequence: UInt64
    private var lastConfigNoticeSequence: UInt64
    private var lastActionNoticeSequence: UInt64
    private var bannerClearWorkItem: DispatchWorkItem?
    private var latestSnapshot: RuntimeStateSnapshot?

    init(viewModel: AppViewModel) {
        self.lastVoiceNoticeSequence = viewModel.snapshot.voice.noticeSequence
        self.lastConfigNoticeSequence = viewModel.snapshot.config.noticeSequence
        self.lastActionNoticeSequence = viewModel.snapshot.actionNoticeSequence
        self.pillPanel = Self.makeNonActivatingPanel(
            rootView: LayerPillRootView(viewModel: viewModel, bannerModel: bannerModel),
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
        let frontmostChanged = (snapshot.frontmostBundleID != lastFrontmostBundleID)
        lastFrontmostBundleID = snapshot.frontmostBundleID

        if let prev = lastLayerID, prev != currentLayer {
            // While RC003 is asleep/disconnected, silently follow foreground app switches
            // so everyday Mac window switching never spams floating HUD pills.
            let suppressIdleAppFlash = (snapshot.device == nil && frontmostChanged)
            if !suppressIdleAppFlash {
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
        }
        lastLayerID = currentLayer

        let voiceSeq = snapshot.voice.noticeSequence
        if voiceSeq != lastVoiceNoticeSequence {
            lastVoiceNoticeSequence = voiceSeq
            if let notice = snapshot.voice.lastNotice, !notice.isEmpty {
                flashBanner(text: notice, isWarning: snapshot.voice.lastNoticeIsWarning, duration: 1.6)
            }
        }

        let configSeq = snapshot.config.noticeSequence
        if configSeq != lastConfigNoticeSequence {
            lastConfigNoticeSequence = configSeq
            if let notice = snapshot.config.lastNotice, !notice.isEmpty {
                let isWarn = snapshot.config.lastNoticeIsWarning
                flashBanner(text: notice, isWarning: isWarn, duration: isWarn ? 2.6 : 1.6)
            }
        }

        let actionSeq = snapshot.actionNoticeSequence
        if actionSeq != lastActionNoticeSequence {
            lastActionNoticeSequence = actionSeq
            if snapshot.hud.activeToolID == nil,
               let notice = snapshot.actionNotice, !notice.isEmpty {
                flashBanner(text: notice, isWarning: false, duration: 0.9)
            }
        }

        updatePanels(snapshot: snapshot)
    }

    private func flashBanner(text: String, isWarning: Bool, duration: TimeInterval) {
        bannerClearWorkItem?.cancel()
        bannerModel.text = text
        bannerModel.isWarning = isWarning
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.bannerModel.text = nil
            self.bannerModel.isWarning = false
            if let latest = self.latestSnapshot {
                self.updatePanels(snapshot: latest)
            }
        }
        bannerClearWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }

    private func updatePanels(snapshot: RuntimeStateSnapshot) {
        // When an interactive Tool (e.g., Grid Pointer / Virtual Keyboard) has taken over the screen, keep HUD quiet.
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
        let hasVoiceActivity = snapshot.voice.isToggleSessionActive ||
            snapshot.voice.isPushToTalkActive ||
            snapshot.voice.remoteStreamElapsedSec != nil
        let hasBanner = bannerModel.text != nil
        let showPill = layerFlashActive ||
            isTransient ||
            snapshot.hud.activeContinuousLabel != nil ||
            hasVoiceActivity ||
            hasBanner

        guard showPill else {
            pillPanel.orderOut(nil)
            return
        }

        if let visibleFrame = screen?.visibleFrame {
            let shadowPad = KM.Layout.shadowCanvasPad
            let edge = KM.Layout.screenEdge
            let contentWidth = min(640, max(240, visibleFrame.width - edge * 2))
            let pillHeightBudget: CGFloat = 36
            let size = NSSize(
                width: contentWidth + shadowPad * 2,
                height: pillHeightBudget + shadowPad * 2
            )
            let origin: CGPoint = switch snapshot.hudConfig.pillPosition {
            case .center:
                CGPoint(
                    x: visibleFrame.midX - size.width / 2,
                    y: visibleFrame.midY - size.height / 2
                )
            case .top:
                CGPoint(
                    x: visibleFrame.midX - size.width / 2,
                    y: visibleFrame.maxY - size.height - edge + shadowPad
                )
            case .bottom:
                CGPoint(
                    x: visibleFrame.midX - size.width / 2,
                    y: visibleFrame.minY + edge - shadowPad
                )
            case .left:
                CGPoint(
                    x: visibleFrame.minX + edge - shadowPad,
                    y: visibleFrame.midY - size.height / 2
                )
            case .right:
                CGPoint(
                    x: visibleFrame.maxX - size.width - edge + shadowPad,
                    y: visibleFrame.midY - size.height / 2
                )
            }
            pillPanel.setFrame(
                NSRect(x: origin.x.rounded(), y: origin.y.rounded(), width: size.width, height: size.height),
                display: true
            )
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
    @ObservedObject var bannerModel: HUDPillBannerModel

    private var pillAlignment: Alignment {
        switch viewModel.snapshot.hudConfig.pillPosition {
        case .center: return .center
        case .top: return .top
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }

    var body: some View {
        let hud = viewModel.snapshot.hud
        let voice = viewModel.snapshot.voice
        let sourceBadge = hud.source.badgeText
        let pillActivity: (text: String, warning: Bool)? = {
            if voice.isPushToTalkActive {
                if let elapsed = voice.remoteStreamElapsedSec {
                    let remaining = max(0, ATVVProtocol.firmwareSessionCapSeconds - elapsed)
                    return (L10n.tr("hud.pill.remoteMicTimer", elapsed), remaining <= 10)
                }
                return (L10n.tr("hud.pill.voiceSource", voice.config.selectedSource.shortLabel), false)
            }
            if let activity = hud.activeContinuousLabel {
                return (activity, false)
            }
            if voice.isToggleSessionActive {
                return (L10n.tr("hud.pill.voiceSource", voice.config.selectedSource.shortLabel), false)
            }
            if let text = bannerModel.text, !text.isEmpty {
                return (text, bannerModel.isWarning)
            }
            return nil
        }()

        HStack(spacing: KM.Space.sm) {
            Image(systemName: hud.activeLayerIcon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(pillActivity?.warning == true ? KM.Overlay.signalWarning : KM.Overlay.inkPrimary)

            Text(hud.activeLayerName)
                .font(KM.TypeScale.body(.semibold))
                .foregroundStyle(KM.Overlay.inkPrimary)
                .lineLimit(1)
                .fixedSize()

            if let sourceBadge {
                Text(sourceBadge)
                    .font(KM.TypeScale.caption(.medium, mono: true))
                    .foregroundStyle(KM.Overlay.inkSecondary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, KM.Space.xs)
                    .padding(.vertical, KM.Space.xxxs)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: pillAlignment)
    }
}
