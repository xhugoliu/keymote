import AppKit
import Combine
import Foundation
import KeymoteCore
import KeymoteMac
import SwiftUI

@MainActor
final class ToolPaletteViewModel: ObservableObject {
    @Published var snapshot: ToolPaletteSnapshot
    @Published var config: ToolPaletteConfig
    @Published var hintText: String?

    init(initialSnapshot: ToolPaletteSnapshot, config: ToolPaletteConfig) {
        self.snapshot = initialSnapshot
        self.config = config
    }
}

/// Shared geometry metrics for the floating non-activating D-Pad Tool Palette panel.
private enum ToolPaletteMetrics {
    static let cardWidth: CGFloat = 156
    static let cardHeight: CGFloat = 58
    static let gridSpacing: CGFloat = KM.Space.sm           // 8 pt
    static let headerHeight: CGFloat = 28
    static let footerHeight: CGFloat = 22
    static let sectionGap: CGFloat = KM.Space.md            // 12 pt
    static let panelPad: CGFloat = KM.Layout.panelInset     // 12 pt
    static let shadowPad: CGFloat = KM.Layout.shadowCanvasPad // 40 pt full-3σ transparent shadow bleed

    static func panelSize(columns: Int, itemCount: Int) -> NSSize {
        let clampedCols = max(1, min(columns, 5))
        let rows = max(1, min(6, (max(1, itemCount) + clampedCols - 1) / clampedCols))
        let gridWidth = CGFloat(clampedCols) * cardWidth + CGFloat(max(0, clampedCols - 1)) * gridSpacing
        let minChromeWidth: CGFloat = 480
        let visibleWidth = max(minChromeWidth, panelPad * 2 + gridWidth)

        let gridHeight = CGFloat(rows) * cardHeight + CGFloat(max(0, rows - 1)) * gridSpacing
        let visibleHeight = panelPad * 2 + headerHeight + sectionGap + gridHeight + sectionGap + footerHeight
        return NSSize(width: visibleWidth + shadowPad * 2, height: visibleHeight + shadowPad * 2)
    }
}

/// Manages the built-in non-activating D-Pad Tool Palette interactive tool (`ToolID.toolPalette`).
/// Uses `.statusBar` panel level so it floats cleanly without stealing focus from the active macOS app.
final class ToolPaletteController: ToolRouter, @unchecked Sendable {
    private let runtime: KeymoteRuntime
    @MainActor private var config: ToolPaletteConfig
    @MainActor private let viewModel: ToolPaletteViewModel
    @MainActor private var panel: NSPanel?
    @MainActor private var engine: ToolPaletteEngine?
    @MainActor private var screens: [NSScreen] = []
    @MainActor private var repeatTimer: DispatchSourceTimer?
    @MainActor private var hintWorkItem: DispatchWorkItem?
    @MainActor private var lastPageIndex: Int = 0
    @MainActor private var lastSelectedIndex: Int = 0

    @MainActor
    init(runtime: KeymoteRuntime, config: ToolPaletteConfig = .rc003Default()) {
        self.runtime = runtime
        self.config = config
        let previewEngine = ToolPaletteEngine(config: config)
        self.viewModel = ToolPaletteViewModel(initialSnapshot: previewEngine.snapshot, config: config)
    }

    // MARK: - ToolRouter (called from runtime engine queue)

    func openTool(id: ToolID) {
        guard id == .toolPalette else { return }
        DispatchQueue.main.async { [weak self] in
            self?.openOnMain()
        }
    }

    func closeTool(id: ToolID) {
        guard id == .toolPalette else { return }
        DispatchQueue.main.async { [weak self] in
            self?.closeOnMain()
        }
    }

    func handleToolKeyEdge(toolID: ToolID, edge: PhysicalKeyEdge) {
        guard toolID == .toolPalette else { return }
        DispatchQueue.main.async { [weak self] in
            self?.processOnMain(.keyEdge(edge))
        }
    }

    func updateToolConfigs(
        gridPointer: GridPointerConfig,
        virtualKeyboard: VirtualKeyboardConfig,
        toolPalette: ToolPaletteConfig,
        appSwitcher: AppSwitcherConfig
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.config = toolPalette
            self.viewModel.config = toolPalette
            if self.engine == nil {
                self.viewModel.snapshot = ToolPaletteEngine(config: toolPalette).snapshot
            }
        }
    }

    // MARK: - Main-Actor Lifecycle & Dispatch

    @MainActor
    private func openOnMain() {
        cancelRepeatTimer()
        hintWorkItem?.cancel()
        hintWorkItem = nil

        let allScreens = NSScreen.screens
        guard !allScreens.isEmpty, !config.pages.isEmpty else {
            runtime.closeActiveTool()
            return
        }
        screens = allScreens

        let mouseLoc = NSEvent.mouseLocation
        let activeIdx = allScreens.firstIndex { NSMouseInRect(mouseLoc, $0.frame, false) } ?? 0

        let startPage = config.rememberLastSelection ? lastPageIndex : 0
        let startItem = config.rememberLastSelection ? lastSelectedIndex : 0
        let eng = ToolPaletteEngine(
            config: config,
            initialPageIndex: startPage,
            initialSelectedIndex: startItem,
            monitorIndex: activeIdx,
            monitorCount: allScreens.count
        )
        engine = eng
        viewModel.config = config
        viewModel.snapshot = eng.snapshot
        viewModel.hintText = nil

        ensurePanel()
        positionAndPresentPanel(on: allScreens[activeIdx], snapshot: eng.snapshot)
    }

    @MainActor
    private func closeOnMain() {
        cancelRepeatTimer()
        hintWorkItem?.cancel()
        hintWorkItem = nil
        if let eng = engine {
            lastPageIndex = eng.pageIndex
            lastSelectedIndex = eng.selectedIndex
        }
        engine = nil
        viewModel.hintText = nil
        panel?.orderOut(nil)
    }

    @MainActor
    private func processOnMain(_ input: ToolPaletteInput) {
        guard var eng = engine else { return }
        let prevCols = eng.snapshot.columns
        let prevCount = eng.snapshot.items.count
        let output = eng.handle(input)
        engine = eng
        viewModel.snapshot = output.snapshot
        lastPageIndex = eng.pageIndex
        lastSelectedIndex = eng.selectedIndex

        var didDismiss = false
        var deferredPostDismissActions: [Action] = []

        for effect in output.effects {
            switch effect {
            case .dismissed:
                didDismiss = true

            case .performAction(let action):
                if didDismiss {
                    deferredPostDismissActions.append(action)
                } else {
                    runtime.performAction(action)
                }

            case .switchMonitor(let nextIdx):
                let allScreens = NSScreen.screens
                guard !allScreens.isEmpty else { break }
                screens = allScreens
                let safeIdx = nextIdx % allScreens.count
                eng.setMonitorIndex(safeIdx, count: allScreens.count)
                engine = eng
                viewModel.snapshot = eng.snapshot
                positionAndPresentPanel(on: allScreens[safeIdx], snapshot: eng.snapshot)
                flashHint(L10n.tr("vk.hint.screenChanged", safeIdx + 1, allScreens.count), duration: 0.9)

            case .scheduleRepeat(let fireAtNs):
                scheduleRepeatTimer(fireAtNs: fireAtNs)

            case .cancelRepeat:
                cancelRepeatTimer()

            case .flashHint(let text):
                flashHint(text, duration: 0.95)
            }
        }

        if didDismiss {
            closeOnMain()
            runtime.closeActiveTool()
            for action in deferredPostDismissActions {
                runtime.performAction(action)
            }
            return
        }

        if eng.snapshot.columns != prevCols || eng.snapshot.items.count != prevCount {
            if let screen = currentScreen(index: eng.monitorIndex) {
                positionAndPresentPanel(on: screen, snapshot: eng.snapshot)
            }
        }
    }

    // MARK: - Timers & Panel Presentation

    @MainActor
    private func scheduleRepeatTimer(fireAtNs: UInt64) {
        cancelRepeatTimer()
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        timer.schedule(deadline: DispatchTime(uptimeNanoseconds: fireAtNs), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.repeatTimer = nil
            self.processOnMain(.repeatTimerFired(atNs: MonotonicClock.nowNanoseconds()))
        }
        repeatTimer = timer
        timer.resume()
    }

    @MainActor
    private func cancelRepeatTimer() {
        repeatTimer?.cancel()
        repeatTimer = nil
    }

    @MainActor
    private func flashHint(_ text: String, duration: TimeInterval) {
        hintWorkItem?.cancel()
        viewModel.hintText = text
        let item = DispatchWorkItem { [weak self] in
            self?.viewModel.hintText = nil
        }
        hintWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }

    @MainActor
    private func ensurePanel() {
        if panel != nil { return }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 320),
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
        p.contentView = NSHostingView(rootView: ToolPaletteOverlayView(viewModel: viewModel))
        panel = p
    }

    @MainActor
    private func positionAndPresentPanel(on screen: NSScreen, snapshot: ToolPaletteSnapshot) {
        ensurePanel()
        let visible = screen.visibleFrame
        let size = ToolPaletteMetrics.panelSize(columns: snapshot.columns, itemCount: snapshot.items.count)
        let x = visible.midX - size.width / 2
        let y = visible.midY - size.height / 2
        panel?.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        panel?.orderFrontRegardless()
    }

    @MainActor
    private func currentScreen(index: Int) -> NSScreen? {
        guard !screens.isEmpty else { return NSScreen.main ?? NSScreen.screens.first }
        let safeIdx = max(0, min(index, screens.count - 1))
        return screens[safeIdx]
    }
}

// MARK: - Unified Monochrome CrAnE Floating Tool Palette View

private struct ToolPaletteOverlayView: View {
    @ObservedObject var viewModel: ToolPaletteViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let snap = viewModel.snapshot
        let cfg = viewModel.config

        VStack(alignment: .leading, spacing: ToolPaletteMetrics.sectionGap) {
            headerBar(snap: snap)
            cardGrid(snap: snap)
            footerLegend(snap: snap, config: cfg)
        }
        .padding(ToolPaletteMetrics.panelPad)
        .background(
            RoundedRectangle(cornerRadius: KM.Layout.panelOuterRadius, style: .continuous)
                .fill(KM.Overlay.surfaceBase)
                .shadow(
                    color: KM.Shadow.panelColor,
                    radius: KM.Shadow.panelRadius,
                    y: KM.Shadow.panelY
                )
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Layout.panelOuterRadius, style: .continuous)
                        .strokeBorder(KM.Overlay.lineDefault, lineWidth: KM.Stroke.regular)
                )
        )
        .padding(ToolPaletteMetrics.shadowPad)
        .animation(KM.Motion.easeOut(KM.Motion.instant, reduceMotion: reduceMotion), value: snap.selectedIndex)
        .animation(KM.Motion.easeOut(KM.Motion.instant, reduceMotion: reduceMotion), value: snap.pageIndex)
    }

    private func headerBar(snap: ToolPaletteSnapshot) -> some View {
        HStack(spacing: KM.Space.sm) {
            // Categorized page tabs
            HStack(spacing: KM.Space.xxs) {
                ForEach(Array(snap.pageNames.enumerated()), id: \.offset) { idx, name in
                    let active = (idx == snap.pageIndex)
                    Text(name)
                        .font(KM.TypeScale.label(active ? .semibold : .medium))
                        .foregroundStyle(active ? KM.Overlay.emphasisInk : KM.Overlay.inkSecondary)
                        .lineLimit(1)
                        .padding(.horizontal, KM.Space.sm)
                        .padding(.vertical, KM.Space.xxs)
                        .background(
                            RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                .fill(active ? KM.Overlay.emphasisFill : Color.clear)
                        )
                }
            }
            .padding(KM.Space.xxxs)
            .background(
                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                    .fill(KM.Overlay.surfaceWell)
                    .overlay(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .strokeBorder(KM.Overlay.lineSubtle, lineWidth: KM.Stroke.hairline)
                    )
            )

            Spacer(minLength: KM.Space.sm)

            if let hint = viewModel.hintText {
                Text(hint)
                    .font(KM.TypeScale.caption(.medium))
                    .foregroundStyle(KM.Overlay.inkPrimary)
                    .lineLimit(1)
            } else if !snap.items.isEmpty {
                Text("\(snap.selectedIndex + 1)/\(snap.items.count)")
                    .font(KM.TypeScale.caption(.medium, mono: true))
                    .foregroundStyle(KM.Overlay.inkMuted)
            }
        }
        .frame(height: ToolPaletteMetrics.headerHeight)
    }

    private func cardGrid(snap: ToolPaletteSnapshot) -> some View {
        let cols = max(1, min(snap.columns, 5))
        let rows = max(1, (snap.items.count + cols - 1) / cols)

        return VStack(spacing: ToolPaletteMetrics.gridSpacing) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: ToolPaletteMetrics.gridSpacing) {
                    ForEach(0..<cols, id: \.self) { col in
                        let idx = row * cols + col
                        if idx < snap.items.count {
                            let item = snap.items[idx]
                            let isSelected = (idx == snap.selectedIndex)
                            let isPressed = (idx == snap.pressedItemIndex)
                            paletteCardTile(item: item, isSelected: isSelected, isPressed: isPressed)
                        } else {
                            Color.clear
                                .frame(width: ToolPaletteMetrics.cardWidth, height: ToolPaletteMetrics.cardHeight)
                        }
                    }
                }
            }
        }
    }

    private func paletteCardTile(item: ToolPaletteItem, isSelected: Bool, isPressed: Bool) -> some View {
        let bg: Color = if isPressed {
            KM.Overlay.emphasisPressed
        } else if isSelected {
            KM.Overlay.emphasisFill
        } else {
            KM.Overlay.surfaceTile
        }

        let titleColor: Color = (isSelected || isPressed) ? KM.Overlay.emphasisInk : KM.Overlay.inkPrimary
        let subColor: Color = (isSelected || isPressed) ? KM.Overlay.emphasisInk.opacity(0.68) : KM.Overlay.inkSecondary
        let iconColor: Color = (isSelected || isPressed) ? KM.Overlay.emphasisInk : KM.Overlay.inkPrimary.opacity(0.88)
        let borderColor: Color = (isSelected || isPressed) ? KM.Overlay.emphasisFill : KM.Overlay.lineSubtle

        return HStack(spacing: KM.Space.sm) {
            Image(systemName: item.resolvedSymbolName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: KM.Space.xxxs) {
                HStack(spacing: KM.Space.xxs) {
                    Text(item.displayTitle)
                        .font(KM.TypeScale.body(.semibold))
                        .foregroundStyle(titleColor)
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    if !item.dismissAfterTrigger {
                        Circle()
                            .fill(subColor.opacity(0.85))
                            .frame(width: 4.5, height: 4.5)
                    }
                }

                Text(item.displaySubtitle)
                    .font(KM.TypeScale.caption(.regular, mono: true))
                    .foregroundStyle(subColor)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, KM.Space.sm)
        .frame(width: ToolPaletteMetrics.cardWidth, height: ToolPaletteMetrics.cardHeight, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: KM.Layout.panelInnerRadius, style: .continuous)
                .fill(bg)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Layout.panelInnerRadius, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: isSelected ? KM.Stroke.regular : KM.Stroke.hairline)
                )
        )
    }

    private func footerLegend(snap: ToolPaletteSnapshot, config: ToolPaletteConfig) -> some View {
        HStack(spacing: KM.Space.sm) {
            RC003LegendSegment([.up, .down, .left, .right], label: L10n.tr("palette.legend.move"), iconSize: 11)
            RC003LegendDot()
            RC003LegendSegment([config.confirmKey], label: L10n.tr("palette.legend.run"), iconSize: 11)
            if let keepKey = config.keepOpenTriggerKey {
                RC003LegendDot()
                RC003LegendSegment([keepKey], label: L10n.tr("palette.legend.keepOpen"), iconSize: 11)
            }
            if snap.pageNames.count > 1 {
                RC003LegendDot()
                RC003LegendSegment([config.prevPageKey, config.nextPageKey], label: L10n.tr("palette.legend.page"), iconSize: 11)
            }
            if snap.monitorCount > 1 {
                RC003LegendDot()
                RC003LegendSegment([config.nextMonitorKey], label: L10n.tr("palette.legend.display"), iconSize: 11)
            }
            Spacer(minLength: 0)
            RC003LegendSegment([config.closeKey], label: L10n.tr("palette.legend.close"), iconSize: 11)
        }
        .frame(height: ToolPaletteMetrics.footerHeight)
    }
}
