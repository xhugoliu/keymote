import AppKit
import Combine
import Foundation
import KeymoteCore
import KeymoteMac
import SwiftUI

@MainActor
final class GridPointerViewModel: ObservableObject {
    @Published var isVisible: Bool = false
    @Published var screenQuartzRect: GridRegion = GridRegion(x: 0, y: 0, width: 1440, height: 900)
    @Published var region: GridRegion = GridRegion(x: 0, y: 0, width: 1440, height: 900)
    @Published var displayStep: GridDisplayStep?
    @Published var showGrid: Bool = true
    @Published var showDiagonals: Bool = true
    @Published var clickAction: GridClickAction = .left
    @Published var dragStartPoint: GridPoint?
    @Published var actionHintText: String?
    @Published var monitorIndex: Int = 0
    @Published var monitorCount: Int = 1
}

/// Manages the built-in Grid Pointer interactive tool (`ToolID.gridPointer`).
/// Conforms to `ToolRouter` so `KeymoteRuntime` forwards physical key edges while active.
final class GridPointerController: ToolRouter, @unchecked Sendable {
    private let runtime: KeymoteRuntime
    private let config: GridPointerConfig

    @MainActor private let viewModel: GridPointerViewModel
    @MainActor private var panel: NSPanel?
    @MainActor private var engine: GridPointerEngine?
    @MainActor private var screens: [NSScreen] = []
    @MainActor private var actionHintWorkItem: DispatchWorkItem?
    @MainActor private var directClickHoldWorkItem: DispatchWorkItem?
    @MainActor private var directClickHoldPending: Bool = false

    @MainActor
    init(runtime: KeymoteRuntime, config: GridPointerConfig = .rc003Default()) {
        self.runtime = runtime
        self.config = config
        self.viewModel = GridPointerViewModel()
    }

    // MARK: - ToolRouter (called from runtime engine queue)

    func openTool(id: ToolID) {
        guard id == .gridPointer else { return }
        DispatchQueue.main.async { [weak self] in
            self?.openOnMain()
        }
    }

    func closeTool(id: ToolID) {
        guard id == .gridPointer else { return }
        DispatchQueue.main.async { [weak self] in
            self?.closeOnMain()
        }
    }

    func handleToolKeyEdge(toolID: ToolID, edge: PhysicalKeyEdge) {
        guard toolID == .gridPointer else { return }
        DispatchQueue.main.async { [weak self] in
            self?.handleKeyEdgeOnMain(edge)
        }
    }

    // MARK: - Main-Actor Lifecycle & Input Handling

    @MainActor
    private func openOnMain() {
        let allScreens = NSScreen.screens
        guard !allScreens.isEmpty else {
            runtime.closeActiveTool()
            return
        }
        screens = allScreens

        let mouseLoc = NSEvent.mouseLocation
        let activeIdx = allScreens.firstIndex { NSMouseInRect(mouseLoc, $0.frame, false) } ?? 0
        let targetScreen = allScreens[activeIdx]
        let qRect = Self.quartzRect(for: targetScreen, allScreens: allScreens)

        let eng = GridPointerEngine(
            config: config,
            initialRegion: qRect,
            monitorIndex: activeIdx,
            monitorCount: allScreens.count
        )
        engine = eng

        ensurePanel()
        syncViewModel(engine: eng, screenQuartzRect: qRect)
        presentPanel(on: targetScreen)
        flashActionHint(eng.clickAction.displayLabel(dragStartPicked: false), duration: 1.0)
    }

    @MainActor
    private func closeOnMain() {
        actionHintWorkItem?.cancel()
        actionHintWorkItem = nil
        cancelDirectClickHoldTimer()
        engine = nil
        viewModel.isVisible = false
        viewModel.actionHintText = nil
        panel?.orderOut(nil)
    }

    @MainActor
    private func cancelDirectClickHoldTimer() {
        directClickHoldWorkItem?.cancel()
        directClickHoldWorkItem = nil
        directClickHoldPending = false
    }

    @MainActor
    private func handleKeyEdgeOnMain(_ edge: PhysicalKeyEdge) {
        guard engine != nil else { return }

        // Symmetric OK gesture: short tap clicks current region center; hold cancels & exits tool.
        if edge.key == config.directClickKey {
            switch edge.kind {
            case .down:
                cancelDirectClickHoldTimer()
                directClickHoldPending = true
                let delaySec = Double(config.directClickHoldCancelMs) / 1000.0
                let item = DispatchWorkItem { [weak self] in
                    guard let self, self.directClickHoldPending else { return }
                    self.directClickHoldPending = false
                    self.directClickHoldWorkItem = nil
                    if var eng = self.engine {
                        _ = eng.cancel()
                        self.engine = eng
                    }
                    self.closeOnMain()
                    self.runtime.closeActiveTool()
                }
                directClickHoldWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + delaySec, execute: item)

            case .up:
                guard directClickHoldPending else { return }
                cancelDirectClickHoldTimer()
                handleKeyDownOnMain(edge.key)
            }
            return
        }

        guard edge.kind == .down else { return }
        cancelDirectClickHoldTimer()
        handleKeyDownOnMain(edge.key)
    }

    @MainActor
    private func handleKeyDownOnMain(_ key: KeyID) {
        guard var eng = engine else { return }
        let outcome = eng.handleKeyDown(key)
        engine = eng

        switch outcome {
        case .ignored:
            break

        case .updated(let showHint):
            let qRect = currentScreenQuartzRect(index: eng.monitorIndex)
            syncViewModel(engine: eng, screenQuartzRect: qRect)
            if showHint {
                let label = eng.clickAction.displayLabel(dragStartPicked: eng.dragStartPoint != nil)
                let duration: TimeInterval = (eng.clickAction == .drag) ? 1.4 : 1.0
                flashActionHint(label, duration: duration)
            }

        case .switchMonitor(let nextIdx):
            let allScreens = NSScreen.screens
            guard !allScreens.isEmpty else { return }
            screens = allScreens
            let safeIdx = nextIdx % allScreens.count
            let nextScreen = allScreens[safeIdx]
            let qRect = Self.quartzRect(for: nextScreen, allScreens: allScreens)
            eng.switchToMonitor(index: safeIdx, region: qRect)
            engine = eng
            syncViewModel(engine: eng, screenQuartzRect: qRect)
            presentPanel(on: nextScreen)
            flashActionHint("屏幕 \(safeIdx + 1) / \(allScreens.count)", duration: 0.9)

        case .dragStartCaptured:
            let qRect = currentScreenQuartzRect(index: eng.monitorIndex)
            syncViewModel(engine: eng, screenQuartzRect: qRect)
            flashActionHint(eng.clickAction.displayLabel(dragStartPicked: true), duration: 1.4)

        case .execute(let point, let action, let dragStart):
            // Hide overlay immediately before synthesizing click/drag, then release tool lock.
            closeOnMain()
            runtime.closeActiveTool()
            let targetPt = CGPoint(x: point.x, y: point.y)
            let startPt = dragStart.map { CGPoint(x: $0.x, y: $0.y) }
            runtime.performGridAction(at: targetPt, action: action, dragStart: startPt)

        case .dismissed:
            closeOnMain()
            runtime.closeActiveTool()
        }
    }

    // MARK: - Helpers

    @MainActor
    private func ensurePanel() {
        if panel != nil { return }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .screenSaver
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = NSHostingView(rootView: GridPointerOverlayView(viewModel: viewModel))
        panel = p
    }

    @MainActor
    private func presentPanel(on screen: NSScreen) {
        ensurePanel()
        panel?.setFrame(screen.frame, display: true)
        panel?.orderFrontRegardless()
    }

    @MainActor
    private func syncViewModel(engine: GridPointerEngine, screenQuartzRect: GridRegion) {
        viewModel.isVisible = !engine.isDone
        viewModel.screenQuartzRect = screenQuartzRect
        viewModel.region = engine.region
        viewModel.displayStep = engine.currentDisplayStep
        viewModel.showGrid = engine.config.showGrid
        viewModel.showDiagonals = engine.config.showDiagonals
        viewModel.clickAction = engine.clickAction
        viewModel.dragStartPoint = engine.dragStartPoint
        viewModel.monitorIndex = engine.monitorIndex
        viewModel.monitorCount = engine.monitorCount
    }

    @MainActor
    private func flashActionHint(_ text: String, duration: TimeInterval) {
        actionHintWorkItem?.cancel()
        viewModel.actionHintText = text
        let item = DispatchWorkItem { [weak self] in
            self?.viewModel.actionHintText = nil
        }
        actionHintWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }

    @MainActor
    private func currentScreenQuartzRect(index: Int) -> GridRegion {
        guard !screens.isEmpty else { return viewModel.screenQuartzRect }
        let safeIdx = max(0, min(index, screens.count - 1))
        return Self.quartzRect(for: screens[safeIdx], allScreens: screens)
    }

    /// Converts AppKit bottom-left `NSScreen.frame` to global Quartz top-left coordinates (`CGEvent`).
    static func quartzRect(for screen: NSScreen, allScreens: [NSScreen]) -> GridRegion {
        let primaryHeight = allScreens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? allScreens.first?.frame.height
            ?? screen.frame.height
        let f = screen.frame
        return GridRegion(
            x: Double(f.origin.x),
            y: Double(primaryHeight - (f.origin.y + f.size.height)),
            width: Double(f.size.width),
            height: Double(f.size.height)
        )
    }
}

// MARK: - Clickey-Style Full-Screen Grid Pointer Overlay View

private struct GridPointerOverlayView: View {
    @ObservedObject var viewModel: GridPointerViewModel

    // Exact Clickey default mask opacity (120 / 255 ≈ 0.47)
    private static let gridMaskOpacity: Double = 120.0 / 255.0

    var body: some View {
        ZStack {
            // 1. Full-screen Clickey translucent dark mask + crisp 1px white grid & U/R/L/D labels
            Canvas { context, size in
                context.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .color(Color.black.opacity(Self.gridMaskOpacity))
                )

                guard let step = viewModel.displayStep else { return }
                let originX = viewModel.screenQuartzRect.x
                let originY = viewModel.screenQuartzRect.y

                let rx = CGFloat(viewModel.region.x - originX)
                let ry = CGFloat(viewModel.region.y - originY)
                let rw = CGFloat(viewModel.region.width)
                let rh = CGFloat(viewModel.region.height)
                let regionRect = CGRect(x: rx, y: ry, width: rw, height: rh)
                let centerPt = CGPoint(x: regionRect.midX, y: regionRect.midY)

                let cols = max(1, step.cols)
                let rows = max(1, step.rows)
                let cellW = rw / CGFloat(cols)
                let cellH = rh / CGFloat(rows)

                // Subtle highlight inside the active region when zoomed past root
                if step.levelIndex > 0 {
                    context.fill(Path(regionRect), with: .color(Color.white.opacity(0.04)))
                }

                // Hierarchical grid lines (stronger major quadrant lines on multi-level combo preview)
                if viewModel.showGrid {
                    if step.subGridDepth > 1 {
                        // Draw fine -> mid -> major lines for instant visual hierarchy
                        var finePath = Path()
                        var midPath = Path()
                        var majorPath = Path()
                        majorPath.addRect(regionRect)

                        let majorColStep = max(1, cols / max(1, step.baseCols))
                        let majorRowStep = max(1, rows / max(1, step.baseRows))
                        let midColStep = max(1, majorColStep / max(1, step.baseCols))
                        let midRowStep = max(1, majorRowStep / max(1, step.baseRows))

                        for col in 1..<cols {
                            let x = rx + CGFloat(col) * cellW
                            let p1 = CGPoint(x: x, y: ry)
                            let p2 = CGPoint(x: x, y: ry + rh)
                            if col % majorColStep == 0 {
                                majorPath.move(to: p1); majorPath.addLine(to: p2)
                            } else if step.subGridDepth >= 3 && col % midColStep == 0 {
                                midPath.move(to: p1); midPath.addLine(to: p2)
                            } else {
                                finePath.move(to: p1); finePath.addLine(to: p2)
                            }
                        }
                        for row in 1..<rows {
                            let y = ry + CGFloat(row) * cellH
                            let p1 = CGPoint(x: rx, y: y)
                            let p2 = CGPoint(x: rx + rw, y: y)
                            if row % majorRowStep == 0 {
                                majorPath.move(to: p1); majorPath.addLine(to: p2)
                            } else if step.subGridDepth >= 3 && row % midRowStep == 0 {
                                midPath.move(to: p1); midPath.addLine(to: p2)
                            } else {
                                finePath.move(to: p1); finePath.addLine(to: p2)
                            }
                        }

                        let fineOpacity = step.subGridDepth >= 3 ? 0.24 : 0.42
                        context.stroke(finePath, with: .color(Color.white.opacity(fineOpacity)), lineWidth: 0.75)
                        if step.subGridDepth >= 3 {
                            context.stroke(midPath, with: .color(Color.white.opacity(0.46)), lineWidth: 0.9)
                        }
                        context.stroke(majorPath, with: .color(Color.white.opacity(0.92)), lineWidth: 1.2)
                    } else {
                        var gridPath = Path()
                        gridPath.addRect(regionRect)
                        for col in 1..<cols {
                            let x = rx + CGFloat(col) * cellW
                            gridPath.move(to: CGPoint(x: x, y: ry))
                            gridPath.addLine(to: CGPoint(x: x, y: ry + rh))
                        }
                        for row in 1..<rows {
                            let y = ry + CGFloat(row) * cellH
                            gridPath.move(to: CGPoint(x: rx, y: y))
                            gridPath.addLine(to: CGPoint(x: rx + rw, y: y))
                        }
                        context.stroke(gridPath, with: .color(Color.white.opacity(0.90)), lineWidth: 1.0)
                    }
                }

                // Subtle diagonals on single-step layers so 8×8 / 4×4 combo grids stay crisp and uncluttered
                if viewModel.showDiagonals && step.subGridDepth == 1 {
                    var diagPath = Path()
                    diagPath.move(to: CGPoint(x: rx, y: ry))
                    diagPath.addLine(to: CGPoint(x: rx + rw, y: ry + rh))
                    diagPath.move(to: CGPoint(x: rx + rw, y: ry))
                    diagPath.addLine(to: CGPoint(x: rx, y: ry + rh))
                    context.stroke(diagPath, with: .color(Color.white.opacity(0.28)), lineWidth: 0.8)
                }

                // Drag preview dashed line from start point to current region center
                if viewModel.clickAction == .drag, let dragStart = viewModel.dragStartPoint {
                    let startPt = CGPoint(x: CGFloat(dragStart.x - originX), y: CGFloat(dragStart.y - originY))
                    var dragLine = Path()
                    dragLine.move(to: startPt)
                    dragLine.addLine(to: centerPt)
                    context.stroke(
                        dragLine,
                        with: .color(Color.white.opacity(0.75)),
                        style: StrokeStyle(lineWidth: 1.6, dash: [8, 6])
                    )

                    let startCircle = Path(ellipseIn: CGRect(x: startPt.x - 6, y: startPt.y - 6, width: 12, height: 12))
                    context.fill(startCircle, with: .color(Color.white.opacity(0.95)))
                    context.stroke(startCircle, with: .color(Color.black.opacity(0.65)), lineWidth: 2)

                    let endRing = Path(ellipseIn: CGRect(x: centerPt.x - 5, y: centerPt.y - 5, width: 10, height: 10))
                    context.stroke(endRing, with: .color(Color.white.opacity(0.92)), lineWidth: 1.6)
                } else {
                    // Subtle center crosshair dot showing exact `OK` click target
                    let dot = Path(ellipseIn: CGRect(x: centerPt.x - 3, y: centerPt.y - 3, width: 6, height: 6))
                    context.fill(dot, with: .color(Color.white.opacity(0.92)))
                    context.stroke(dot, with: .color(Color.black.opacity(0.60)), lineWidth: 1.2)
                }

                // Render crisp vector arrows for directional labels (↑ → ← ↓), fallback to text otherwise
                let charLen = max(1, step.labels.first?.count ?? 1)
                let widthBound = cellW / max(1.6, CGFloat(charLen) * 1.12)
                let heightRatio: CGFloat = switch charLen {
                case 2: 0.42
                case 3...: 0.34
                default: 0.36
                }
                let heightBound = cellH * heightRatio
                let glyphSize = min(32, max(8.5, min(widthBound, heightBound)))
                let font = Font.system(size: glyphSize, weight: .semibold, design: charLen > 1 ? .monospaced : .rounded)

                for (index, label) in step.labels.enumerated() {
                    let row = index / cols
                    let col = index % cols
                    guard row < rows else { break }
                    let cx = rx + (CGFloat(col) + 0.5) * cellW
                    let cy = ry + (CGFloat(row) + 0.5) * cellH

                    if let arrows = Self.parseArrowSequence(label) {
                        Self.drawArrowSequence(
                            in: &context,
                            arrows: arrows,
                            center: CGPoint(x: cx, y: cy),
                            glyphSize: glyphSize
                        )
                    } else {
                        var shadowedCtx = context
                        shadowedCtx.addFilter(.shadow(color: .black.opacity(0.65), radius: 3, x: 0, y: 1))
                        let text = Text(label.uppercased())
                            .font(font)
                            .foregroundColor(.white)
                        shadowedCtx.draw(text, at: CGPoint(x: cx, y: cy), anchor: .center)
                    }
                }
            }
            .ignoresSafeArea()

            // 2. Clickey-style floating center action hint pill
            if let hint = viewModel.actionHintText {
                Text(hint)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.black.opacity(0.42))
                            .overlay(Capsule().strokeBorder(OverlayTheme.hairline, lineWidth: 1))
                    )
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 3)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            // 3. Compact bottom legend bar aligned with OverlayTheme
            VStack {
                Spacer()
                bottomLegend
                    .padding(.bottom, 22)
            }
        }
        .animation(.easeOut(duration: 0.12), value: viewModel.actionHintText)
    }

    private var bottomLegend: some View {
        let stepNum = (viewModel.displayStep?.levelIndex ?? 0) + 1
        let totalSteps = viewModel.displayStep?.totalLevels ?? 6
        let actionText = viewModel.clickAction.displayLabel(dragStartPicked: viewModel.dragStartPoint != nil)

        return HStack(spacing: 12) {
            Text(actionText)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.green)

            Text("·")
                .foregroundStyle(OverlayTheme.textMuted)

            Text("第 \(stepNum)/\(totalSteps) 级")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(OverlayTheme.textPrimary)

            Text("·")
                .foregroundStyle(OverlayTheme.textMuted)

            Text("↑↓←→ 裁剪  ·  OK 短按点击 / 长按退出  ·  返回 撤销  ·  主页/音± 切动作\(viewModel.monitorCount > 1 ? "  ·  菜单 切屏" : "")")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(OverlayTheme.textSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(0.56))
                .overlay(Capsule().strokeBorder(OverlayTheme.hairline, lineWidth: 1))
        )
        .shadow(color: .black.opacity(0.38), radius: 8, y: 2)
    }

    // MARK: - Crisp Vector Arrow Renderer

    private enum ArrowToken { case up, right, left, down }

    private static func parseArrowSequence(_ label: String) -> [ArrowToken]? {
        guard !label.isEmpty else { return nil }
        var result: [ArrowToken] = []
        result.reserveCapacity(label.count)
        for ch in label {
            switch ch {
            case "↑": result.append(.up)
            case "→": result.append(.right)
            case "←": result.append(.left)
            case "↓": result.append(.down)
            default: return nil
            }
        }
        return result
    }

    private static func drawArrowSequence(
        in context: inout GraphicsContext,
        arrows: [ArrowToken],
        center: CGPoint,
        glyphSize: CGFloat
    ) {
        let count = arrows.count
        let spacing = glyphSize * 0.34
        let totalWidth = CGFloat(count) * glyphSize + CGFloat(max(0, count - 1)) * spacing
        let startX = center.x - totalWidth / 2 + glyphSize / 2
        let lineWidth = max(1.6, glyphSize * 0.145)
        let strokeStyle = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)

        // Subtle progressive emphasis: 1st arrow brightest (immediate next tap), 2nd/3rd slightly softer
        let opacities: [Double] = [0.98, 0.78, 0.62]

        for (idx, arrow) in arrows.enumerated() {
            let cx = startX + CGFloat(idx) * (glyphSize + spacing)
            let path = arrowPath(arrow, center: CGPoint(x: cx, y: center.y), size: glyphSize)
            let alpha = idx < opacities.count ? opacities[idx] : 0.62

            // Crisp dark halo shadow for readability over any bright wallpaper/window
            var shadowPath = path
            shadowPath = shadowPath.applying(CGAffineTransform(translationX: 0, y: 1))
            context.stroke(
                shadowPath,
                with: .color(Color.black.opacity(0.55)),
                style: StrokeStyle(lineWidth: lineWidth + 1.8, lineCap: .round, lineJoin: .round)
            )
            context.stroke(path, with: .color(Color.white.opacity(alpha)), style: strokeStyle)
        }
    }

    private static func arrowPath(_ arrow: ArrowToken, center: CGPoint, size: CGFloat) -> Path {
        let r = size * 0.42
        let head = size * 0.28
        var p = Path()

        switch arrow {
        case .up:
            p.move(to: CGPoint(x: center.x, y: center.y + r))
            p.addLine(to: CGPoint(x: center.x, y: center.y - r))
            p.move(to: CGPoint(x: center.x - head, y: center.y - r + head))
            p.addLine(to: CGPoint(x: center.x, y: center.y - r))
            p.addLine(to: CGPoint(x: center.x + head, y: center.y - r + head))

        case .down:
            p.move(to: CGPoint(x: center.x, y: center.y - r))
            p.addLine(to: CGPoint(x: center.x, y: center.y + r))
            p.move(to: CGPoint(x: center.x - head, y: center.y + r - head))
            p.addLine(to: CGPoint(x: center.x, y: center.y + r))
            p.addLine(to: CGPoint(x: center.x + head, y: center.y + r - head))

        case .left:
            p.move(to: CGPoint(x: center.x + r, y: center.y))
            p.addLine(to: CGPoint(x: center.x - r, y: center.y))
            p.move(to: CGPoint(x: center.x - r + head, y: center.y - head))
            p.addLine(to: CGPoint(x: center.x - r, y: center.y))
            p.addLine(to: CGPoint(x: center.x - r + head, y: center.y + head))

        case .right:
            p.move(to: CGPoint(x: center.x - r, y: center.y))
            p.addLine(to: CGPoint(x: center.x + r, y: center.y))
            p.move(to: CGPoint(x: center.x + r - head, y: center.y - head))
            p.addLine(to: CGPoint(x: center.x + r, y: center.y))
            p.addLine(to: CGPoint(x: center.x + r - head, y: center.y + head))
        }

        return p
    }
}
