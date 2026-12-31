import AppKit
import Combine
import KeymoteCore
import KeymoteMac
import SwiftUI

@MainActor
final class HUDPillBannerModel: ObservableObject {
    @Published var text: String?
    @Published var isWarning: Bool = false
    @Published var countdownOverlayIcon: String?
    @Published var countdownOverlayTitle: String?
    @Published var countdownSeconds: Int?
    @Published var alignmentOverride: HUDPillPosition?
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
    private var lastOverlayCountdownSequence: UInt64
    private var bannerClearWorkItem: DispatchWorkItem?
    private var countdownClearWorkItem: DispatchWorkItem?
    private var latestSnapshot: RuntimeStateSnapshot?

    private static let overlayPillLevel = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)

    init(viewModel: AppViewModel) {
        self.lastVoiceNoticeSequence = viewModel.snapshot.voice.noticeSequence
        self.lastConfigNoticeSequence = viewModel.snapshot.config.noticeSequence
        self.lastActionNoticeSequence = viewModel.snapshot.actionNoticeSequence
        self.lastOverlayCountdownSequence = viewModel.snapshot.overlayIdleCountdownSequence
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

        let isOverlayActive = (snapshot.hud.activeToolID != nil) || snapshot.hud.isOverviewInteractive
        if !isOverlayActive || snapshot.overlayIdleCountdownSeconds == nil {
            clearOverlayCountdown()
        } else if snapshot.overlayIdleCountdownSequence != lastOverlayCountdownSequence,
                  let sec = snapshot.overlayIdleCountdownSeconds {
            lastOverlayCountdownSequence = snapshot.overlayIdleCountdownSequence
            let (icon, title) = overlayIdentity(for: snapshot)
            // 10s acts as an early heads-up (1.8s flash, then disappears cleanly until 5s);
            // 5/4/3/2/1 ticks arrive 1s apart so 1.4s keeps them seamlessly visible without flicker.
            let duration: TimeInterval = (sec > 5) ? 1.8 : 1.4
            flashOverlayCountdown(icon: icon, title: title, seconds: sec, duration: duration)
        }

        updatePanels(snapshot: snapshot)
    }

    private func overlayIdentity(for snapshot: RuntimeStateSnapshot) -> (icon: String, title: String) {
        if let toolID = snapshot.hud.activeToolID {
            if let ref = snapshot.hud.availableTools.first(where: { $0.id == toolID }) {
                return (ref.icon, ref.name)
            }
            return (KeymoteIconCatalog.defaultToolIcon(for: toolID), toolID.displayName)
        }
        return ("square.grid.2x2", L10n.tr("hud.pill.overviewTitle"))
    }

    private func flashOverlayCountdown(icon: String, title: String, seconds: Int, duration: TimeInterval) {
        countdownClearWorkItem?.cancel()
        bannerModel.countdownOverlayIcon = icon
        bannerModel.countdownOverlayTitle = title
        bannerModel.countdownSeconds = seconds
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.bannerModel.countdownOverlayIcon = nil
            self.bannerModel.countdownOverlayTitle = nil
            self.bannerModel.countdownSeconds = nil
            self.bannerModel.alignmentOverride = nil
            if let latest = self.latestSnapshot {
                self.updatePanels(snapshot: latest)
            }
        }
        countdownClearWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }

    private func clearOverlayCountdown() {
        countdownClearWorkItem?.cancel()
        countdownClearWorkItem = nil
        if bannerModel.countdownSeconds != nil || bannerModel.alignmentOverride != nil {
            bannerModel.countdownOverlayIcon = nil
            bannerModel.countdownOverlayTitle = nil
            bannerModel.countdownSeconds = nil
            bannerModel.alignmentOverride = nil
        }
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
        let screen = activeMouseScreen()
        let isOverlayActive = (snapshot.hud.activeToolID != nil) || snapshot.hud.isOverviewInteractive
        let hasOverlayCountdown = isOverlayActive && (bannerModel.countdownSeconds != nil)

        // When an interactive Tool (e.g., Grid Pointer / Virtual Keyboard / Tool Palette / App Switcher)
        // owns the screen, keep regular HUD banners quiet and only surface the idle countdown pill above it.
        if snapshot.hud.activeToolID != nil {
            overlayPanel.orderOut(nil)
            if hasOverlayCountdown {
                presentPillPanel(snapshot: snapshot, screen: screen, forOverlayCountdown: true)
            } else {
                pillPanel.orderOut(nil)
            }
            return
        }

        if snapshot.hud.showOverview {
            if let frame = screen?.frame {
                overlayPanel.setFrame(frame, display: true)
            }
            overlayPanel.orderFrontRegardless()
            if hasOverlayCountdown {
                presentPillPanel(snapshot: snapshot, screen: screen, forOverlayCountdown: true)
            } else {
                pillPanel.orderOut(nil)
            }
            return
        }

        overlayPanel.orderOut(nil)
        bannerModel.alignmentOverride = nil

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

        presentPillPanel(snapshot: snapshot, screen: screen, forOverlayCountdown: false)
    }

    private func presentPillPanel(
        snapshot: RuntimeStateSnapshot,
        screen: NSScreen?,
        forOverlayCountdown: Bool
    ) {
        let (position, extraVerticalOffset) = resolvePillPlacement(
            snapshot: snapshot,
            forOverlayCountdown: forOverlayCountdown
        )
        bannerModel.alignmentOverride = forOverlayCountdown ? position : nil
        pillPanel.level = forOverlayCountdown ? Self.overlayPillLevel : .statusBar

        if let visibleFrame = screen?.visibleFrame {
            let shadowPad = KM.Layout.shadowCanvasPad
            let edge = KM.Layout.screenEdge
            let contentWidth = min(640, max(240, visibleFrame.width - edge * 2))
            let pillHeightBudget: CGFloat = 36
            let size = NSSize(
                width: contentWidth + shadowPad * 2,
                height: pillHeightBudget + shadowPad * 2
            )
            let origin: CGPoint = switch position {
            case .center:
                CGPoint(
                    x: visibleFrame.midX - size.width / 2,
                    y: visibleFrame.midY - size.height / 2
                )
            case .top:
                CGPoint(
                    x: visibleFrame.midX - size.width / 2,
                    y: visibleFrame.maxY - size.height - edge - extraVerticalOffset + shadowPad
                )
            case .bottom:
                CGPoint(
                    x: visibleFrame.midX - size.width / 2,
                    y: visibleFrame.minY + edge + extraVerticalOffset - shadowPad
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

    /// Resolves collision-free placement for the idle countdown pill across all 5 overlays while
    /// respecting the user's configured `hud.pillPosition` wherever it does not overlap active chrome.
    private func resolvePillPlacement(
        snapshot: RuntimeStateSnapshot,
        forOverlayCountdown: Bool
    ) -> (position: HUDPillPosition, extraVerticalOffset: CGFloat) {
        let preferred = snapshot.hudConfig.pillPosition
        guard forOverlayCountdown else { return (preferred, 0) }

        if let toolID = snapshot.hud.activeToolID {
            switch toolID {
            case .virtualKeyboard:
                let rawDock = UserDefaults.standard.string(forKey: VirtualKeyboardController.dockPositionDefaultsKey)
                let dock = rawDock.flatMap(VirtualKeyboardDockPosition.init(rawValue:)) ?? .bottom
                switch (preferred, dock) {
                case (.bottom, .bottom): return (.top, 0)
                case (.top, .top): return (.bottom, 0)
                case (.left, .left): return (.right, 0)
                case (.right, .right): return (.left, 0)
                default: return (preferred, 0)
                }

            case .toolPalette:
                return (preferred == .center ? .top : preferred, 0)

            case .gridPointer:
                if preferred == .bottom {
                    return (.bottom, 48)
                }
                return (preferred, 0)

            case .appSwitcher:
                if preferred == .bottom {
                    return (.bottom, 48)
                }
                if preferred == .center {
                    return (.top, 0)
                }
                return (preferred, 0)

            default:
                return (preferred, 0)
            }
        }

        // Full-screen interactive Overview: top tab bar + bottom footer bar + centered RC003 diagram.
        switch preferred {
        case .bottom, .center:
            return (.bottom, 48)
        case .top:
            return (.top, 52)
        case .left, .right:
            return (preferred, 0)
        }
    }

    private func activeMouseScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }
}

struct LayerPillRootView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var bannerModel: HUDPillBannerModel

    private var pillAlignment: Alignment {
        switch bannerModel.alignmentOverride ?? viewModel.snapshot.hudConfig.pillPosition {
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
        let isOverlayActive = (hud.activeToolID != nil) || hud.isOverviewInteractive
        let countdownSeconds = isOverlayActive ? bannerModel.countdownSeconds : nil
        let pillActivity: (text: String, warning: Bool)? = {
            if let sec = countdownSeconds {
                return (L10n.tr("hud.pill.overlayIdleCountdown", sec), sec <= 5)
            }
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

        let leadingIcon = countdownSeconds != nil
            ? (bannerModel.countdownOverlayIcon ?? "timer")
            : hud.activeLayerIcon
        let leadingTitle = countdownSeconds != nil
            ? (bannerModel.countdownOverlayTitle ?? L10n.tr("hud.pill.overviewTitle"))
            : hud.activeLayerName

        HStack(spacing: KM.Space.sm) {
            Image(systemName: leadingIcon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(pillActivity?.warning == true ? KM.Overlay.signalWarning : KM.Overlay.inkPrimary)

            Text(leadingTitle)
                .font(KM.TypeScale.body(.semibold))
                .foregroundStyle(KM.Overlay.inkPrimary)
                .lineLimit(1)
                .fixedSize()

            if countdownSeconds == nil, let sourceBadge {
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
                    .font(KM.TypeScale.label(.medium, mono: true).monospacedDigit())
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
