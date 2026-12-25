import AppKit
import Combine
import Foundation
import KeymoteCore
import KeymoteMac
import SwiftUI

@MainActor
final class VirtualKeyboardViewModel: ObservableObject {
    @Published var snapshot: VirtualKeyboardSnapshot
    @Published var hintText: String?
    @Published var inputSourceLabel: String = "ABC"

    init(initialSnapshot: VirtualKeyboardSnapshot) {
        self.snapshot = initialSnapshot
    }
}

/// Manages the built-in non-activating D-Pad Virtual Keyboard interactive tool (`ToolID.virtualKeyboard`).
/// Uses `.statusBar` panel level so it stays above full-screen apps without obscuring IME candidate popups.
final class VirtualKeyboardController: ToolRouter, @unchecked Sendable {
    private let runtime: KeymoteRuntime
    private let config: VirtualKeyboardConfig

    @MainActor private let viewModel: VirtualKeyboardViewModel
    @MainActor private var panel: NSPanel?
    @MainActor private var engine: VirtualKeyboardEngine?
    @MainActor private var screens: [NSScreen] = []
    @MainActor private var timers: [VirtualKeyboardTimerKind: DispatchSourceTimer] = [:]
    @MainActor private var hintWorkItem: DispatchWorkItem?
    @MainActor private var inputSourceObserver: NSObjectProtocol?

    // Fixed panel dimensions for uniform 10×4 orthographic grid
    private static let panelSize = NSSize(width: 604, height: 296)

    @MainActor
    init(runtime: KeymoteRuntime, config: VirtualKeyboardConfig = .rc003Default()) {
        self.runtime = runtime
        self.config = config
        let previewEngine = VirtualKeyboardEngine(config: config)
        self.viewModel = VirtualKeyboardViewModel(initialSnapshot: previewEngine.snapshot)
    }

    // MARK: - ToolRouter (called from runtime engine queue)

    func openTool(id: ToolID) {
        guard id == .virtualKeyboard else { return }
        DispatchQueue.main.async { [weak self] in
            self?.openOnMain()
        }
    }

    func closeTool(id: ToolID) {
        guard id == .virtualKeyboard else { return }
        DispatchQueue.main.async { [weak self] in
            self?.closeOnMain()
        }
    }

    func handleToolKeyEdge(toolID: ToolID, edge: PhysicalKeyEdge) {
        guard toolID == .virtualKeyboard else { return }
        DispatchQueue.main.async { [weak self] in
            self?.processOnMain(.keyEdge(edge))
        }
    }

    // MARK: - Main-Actor Lifecycle & Dispatch

    @MainActor
    private func openOnMain() {
        cancelAllTimers()
        hintWorkItem?.cancel()
        hintWorkItem = nil

        let allScreens = NSScreen.screens
        guard !allScreens.isEmpty else {
            runtime.closeActiveTool()
            return
        }
        screens = allScreens

        let mouseLoc = NSEvent.mouseLocation
        let activeIdx = allScreens.firstIndex { NSMouseInRect(mouseLoc, $0.frame, false) } ?? 0

        let eng = VirtualKeyboardEngine(
            config: config,
            monitorIndex: activeIdx,
            monitorCount: allScreens.count
        )
        engine = eng
        viewModel.snapshot = eng.snapshot
        viewModel.hintText = nil
        viewModel.inputSourceLabel = InputSourceManager.currentBadge().shortLabel

        startObservingInputSource()
        ensurePanel()
        positionAndPresentPanel(on: allScreens[activeIdx], dockPosition: eng.dockPosition)
    }

    @MainActor
    private func closeOnMain() {
        cancelAllTimers()
        hintWorkItem?.cancel()
        hintWorkItem = nil
        stopObservingInputSource()
        engine = nil
        viewModel.hintText = nil
        panel?.orderOut(nil)
    }

    @MainActor
    private func processOnMain(_ input: VirtualKeyboardInput) {
        guard var eng = engine else { return }
        let prevDock = eng.dockPosition
        let output = eng.handle(input)
        engine = eng
        viewModel.snapshot = output.snapshot

        var didDismiss = false
        for effect in output.effects {
            switch effect {
            case .emitChord(let chord):
                runtime.tapKeyChord(chord)

            case .emitMedia(let mediaKey):
                runtime.performAction(.systemMedia(mediaKey))

            case .emitSystemAction(let sysAction):
                runtime.performAction(.systemAction(sysAction))

            case .switchInputSource:
                let badge = InputSourceManager.switchToNextInputSource()
                viewModel.inputSourceLabel = badge.shortLabel
                flashHint("输入法：\(badge.localizedName)", duration: 1.0)

            case .switchMonitor(let nextIdx):
                let allScreens = NSScreen.screens
                guard !allScreens.isEmpty else { break }
                screens = allScreens
                let safeIdx = nextIdx % allScreens.count
                eng.setMonitorIndex(safeIdx, count: allScreens.count)
                engine = eng
                viewModel.snapshot = eng.snapshot
                positionAndPresentPanel(on: allScreens[safeIdx], dockPosition: eng.dockPosition)
                flashHint("屏幕 \(safeIdx + 1) / \(allScreens.count)", duration: 0.9)

            case .scheduleTimer(let kind, let fireAtNs):
                scheduleTimer(kind: kind, fireAtNs: fireAtNs)

            case .cancelTimer(let kind):
                cancelTimer(kind: kind)

            case .flashHint(let text):
                flashHint(text, duration: 0.95)

            case .dismissed:
                didDismiss = true
            }
        }

        if didDismiss {
            closeOnMain()
            runtime.closeActiveTool()
            return
        }

        if eng.dockPosition != prevDock {
            let screen = currentScreen(index: eng.monitorIndex)
            if let screen {
                positionAndPresentPanel(on: screen, dockPosition: eng.dockPosition)
            }
        }
    }

    // MARK: - Timers (monotonic uptime nanoseconds aligned with engine timestamps)

    @MainActor
    private func scheduleTimer(kind: VirtualKeyboardTimerKind, fireAtNs: UInt64) {
        cancelTimer(kind: kind)
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        timer.schedule(deadline: DispatchTime(uptimeNanoseconds: fireAtNs), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.timers.removeValue(forKey: kind)
            self.processOnMain(.timerFired(kind, atNs: MonotonicClock.nowNanoseconds()))
        }
        timers[kind] = timer
        timer.resume()
    }

    @MainActor
    private func cancelTimer(kind: VirtualKeyboardTimerKind) {
        if let existing = timers.removeValue(forKey: kind) {
            existing.cancel()
        }
    }

    @MainActor
    private func cancelAllTimers() {
        for (_, timer) in timers {
            timer.cancel()
        }
        timers.removeAll()
    }

    // MARK: - Panel & Input Source Observation

    @MainActor
    private func ensurePanel() {
        if panel != nil { return }
        let p = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        // `.statusBar` floats above regular & fullscreen windows while letting macOS IME candidate popups render above it.
        p.level = .statusBar
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = NSHostingView(rootView: VirtualKeyboardOverlayView(viewModel: viewModel))
        panel = p
    }

    @MainActor
    private func positionAndPresentPanel(on screen: NSScreen, dockPosition: VirtualKeyboardDockPosition) {
        ensurePanel()
        let visible = screen.visibleFrame
        let size = Self.panelSize
        let rawOrigin: CGPoint = switch dockPosition {
        case .bottom:
            CGPoint(x: visible.midX - size.width / 2.0, y: visible.minY + 26.0)
        case .top:
            CGPoint(x: visible.midX - size.width / 2.0, y: visible.maxY - size.height - 20.0)
        case .left:
            CGPoint(x: visible.minX + 22.0, y: visible.midY - size.height / 2.0)
        case .right:
            CGPoint(x: visible.maxX - size.width - 22.0, y: visible.midY - size.height / 2.0)
        }
        let maxX = max(visible.minX + 8.0, visible.maxX - size.width - 8.0)
        let maxY = max(visible.minY + 8.0, visible.maxY - size.height - 8.0)
        let x = min(max(rawOrigin.x, visible.minX + 8.0), maxX).rounded()
        let y = min(max(rawOrigin.y, visible.minY + 8.0), maxY).rounded()
        panel?.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        panel?.orderFrontRegardless()
    }

    @MainActor
    private func currentScreen(index: Int) -> NSScreen? {
        let allScreens = screens.isEmpty ? NSScreen.screens : screens
        guard !allScreens.isEmpty else { return nil }
        let safeIdx = max(0, min(index, allScreens.count - 1))
        return allScreens[safeIdx]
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
    private func startObservingInputSource() {
        stopObservingInputSource()
        inputSourceObserver = DistributedNotificationCenter.default().addObserver(
            forName: InputSourceManager.selectionChangedNotificationName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.viewModel.inputSourceLabel = InputSourceManager.currentBadge().shortLabel
            }
        }
    }

    @MainActor
    private func stopObservingInputSource() {
        if let obs = inputSourceObserver {
            DistributedNotificationCenter.default().removeObserver(obs)
            inputSourceObserver = nil
        }
    }
}

// MARK: - Compact Non-Activating Orthographic Virtual Keyboard View

private struct VirtualKeyboardOverlayView: View {
    @ObservedObject var viewModel: VirtualKeyboardViewModel

    private static let accent = Color(red: 0.204, green: 0.780, blue: 0.349) // #34C759
    private static let stickyColor = Color(red: 1.0, green: 0.624, blue: 0.039) // Amber
    private static let lockedColor = Color(red: 0.039, green: 0.518, blue: 1.0) // Vivid Blue

    var body: some View {
        let snap = viewModel.snapshot

        VStack(spacing: 9) {
            headerBar(snap: snap)
            keyGrid(snap: snap)
            footerLegend
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(white: 0.06).opacity(0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(OverlayTheme.hairline, lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(0.55), radius: 20, y: 8)
        .padding(8)
        .animation(.easeOut(duration: 0.08), value: snap.cursorCellIndex)
        .animation(.easeOut(duration: 0.10), value: snap.pageIndex)
        .animation(.easeOut(duration: 0.10), value: viewModel.hintText)
    }

    // MARK: - Header Bar (Page Tabs + Active Modifier Pills + Input Source)

    private func headerBar(snap: VirtualKeyboardSnapshot) -> some View {
        HStack(spacing: 10) {
            // Left: Virtual Keyboard Page Tabs
            HStack(spacing: 4) {
                ForEach(Array(snap.pageNames.enumerated()), id: \.offset) { idx, name in
                    let isSelected = idx == snap.pageIndex
                    Text(name)
                        .font(.system(size: 11, weight: isSelected ? .bold : .medium, design: .rounded))
                        .foregroundStyle(isSelected ? Color.white : OverlayTheme.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule(style: .continuous)
                                .fill(isSelected ? Self.accent.opacity(0.28) : Color.clear)
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(isSelected ? Self.accent.opacity(0.80) : Color.clear, lineWidth: 1)
                                )
                        )
                }
            }
            .padding(3)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.06))
                    .overlay(Capsule().strokeBorder(OverlayTheme.hairlineMuted, lineWidth: 0.8))
            )

            Spacer(minLength: 4)

            // Center: Live Hint Toast OR Stacked Active Modifier Strip
            if let hint = viewModel.hintText {
                Text(hint)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(Self.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Self.accent.opacity(0.16))
                            .overlay(Capsule().strokeBorder(Self.accent.opacity(0.45), lineWidth: 0.8))
                    )
            } else if !snap.activeModifiers.isEmpty {
                HStack(spacing: 4) {
                    ForEach(snap.activeModifiers) { badge in
                        let color = badge.state == .locked ? Self.lockedColor : Self.stickyColor
                        HStack(spacing: 3) {
                            Text(badge.modifier.shortSymbol)
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                            if let tag = badge.state.badgeLabel {
                                Text(tag)
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 3)
                                    .padding(.vertical, 0.5)
                                    .background(Capsule().fill(Color.black.opacity(0.28)))
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            Capsule(style: .continuous)
                                .fill(color.opacity(badge.state == .locked ? 0.55 : 0.34))
                                .overlay(Capsule().strokeBorder(color.opacity(0.9), lineWidth: 0.9))
                        )
                    }
                }
            } else {
                Text("虚拟键盘 · 正交 QWERTY")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(OverlayTheme.textMuted)
            }

            Spacer(minLength: 4)

            // Right: Live macOS Input Source Badge + Dock Position
            HStack(spacing: 6) {
                Text(viewModel.inputSourceLabel)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(OverlayTheme.textPrimary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.10))
                            .overlay(Capsule().strokeBorder(OverlayTheme.hairline, lineWidth: 0.8))
                    )

                Text(snap.dockPosition.shortBadge)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(OverlayTheme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.06))
                    )
            }
        }
        .frame(height: 28)
    }

    // MARK: - 10×4 Orthographic Key Grid

    private func keyGrid(snap: VirtualKeyboardSnapshot) -> some View {
        VStack(spacing: 5) {
            ZStack {
                VStack(spacing: 5) {
                    ForEach(0..<max(0, snap.rows - 1), id: \.self) { row in
                        keyRowView(snap: snap, row: row)
                    }
                }
                if snap.cols == 10 && snap.pageIndex > 0 {
                    Rectangle()
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 1)
                        .padding(.vertical, 3)
                }
            }

            if snap.rows > 1 {
                Rectangle()
                    .fill(Color.white.opacity(0.11))
                    .frame(height: 1)
                    .padding(.vertical, 1)

                keyRowView(snap: snap, row: snap.rows - 1)
            } else if snap.rows == 1 {
                keyRowView(snap: snap, row: 0)
            }
        }
    }

    private func keyRowView(snap: VirtualKeyboardSnapshot, row: Int) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<snap.cols, id: \.self) { col in
                let idx = row * snap.cols + col
                if idx < snap.cells.count {
                    keyTile(
                        cell: snap.cells[idx],
                        isFocused: row == snap.cursorRow && col == snap.cursorCol,
                        isPressed: snap.pressedCellIndex == idx,
                        shiftActive: snap.isShiftActive,
                        modifierStates: snap.modifierStates
                    )
                }
            }
        }
    }

    private func keyTile(
        cell: VirtualKeyboardCell,
        isFocused: Bool,
        isPressed: Bool,
        shiftActive: Bool,
        modifierStates: [ModifierKey: ModifierLatchState]
    ) -> some View {
        let latchState: ModifierLatchState = {
            if case .modifier(let mod) = cell.kind {
                return modifierStates[mod] ?? .off
            }
            return .off
        }()

        let isModifierKey: Bool = {
            if case .modifier = cell.kind { return true }
            return false
        }()

        let isControlKey: Bool = {
            switch cell.kind {
            case .clearModifiers, .switchInputSource, .cycleDockPosition, .switchMonitor, .dismiss, .media, .systemAction:
                return true
            default:
                return false
            }
        }()

        let isNumpadDigit: Bool = {
            if case .key(let k) = cell.kind {
                switch k {
                case .digit0, .digit1, .digit2, .digit3, .digit4, .digit5, .digit6, .digit7, .digit8, .digit9:
                    return true
                default:
                    return false
                }
            }
            return false
        }()

        let fillColor: Color = {
            if isPressed {
                return Self.accent.opacity(0.55)
            }
            switch latchState {
            case .locked:
                return Self.lockedColor.opacity(isFocused ? 0.56 : 0.42)
            case .sticky:
                return Self.stickyColor.opacity(isFocused ? 0.44 : 0.28)
            case .off:
                if isFocused {
                    return Self.accent.opacity(0.28)
                }
                if isModifierKey {
                    return Color.white.opacity(0.06)
                }
                if isNumpadDigit {
                    return Color.white.opacity(0.16)
                }
                if isControlKey {
                    return Color.white.opacity(0.08)
                }
                return Color.white.opacity(0.10)
            }
        }()

        let borderColor: Color = {
            if isFocused {
                return Color.white.opacity(0.96)
            }
            switch latchState {
            case .locked:
                return Self.lockedColor.opacity(0.90)
            case .sticky:
                return Self.stickyColor.opacity(0.88)
            case .off:
                return Color.white.opacity(isModifierKey ? 0.12 : 0.15)
            }
        }()

        let borderWidth: CGFloat = isFocused ? 2.0 : (latchState != .off ? 1.2 : 0.8)
        let label = cell.displayLabel(shiftActive: shiftActive)
        let showSecondaryHint = !shiftActive && cell.shiftedLabel != nil && cell.shiftedLabel != cell.label.uppercased() && cell.shiftedLabel != cell.label

        let fontSize: CGFloat = {
            if label.count >= 4 { return 11 }
            if label.count == 3 { return 12 }
            if label.count == 2 { return 13 }
            return 16
        }()

        return ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(fillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: borderWidth)
                )
                .shadow(color: isFocused ? Self.accent.opacity(0.45) : .clear, radius: isFocused ? 6 : 0)

            // Secondary shifted symbol preview in top-right for dual-symbol ANSI keys (e.g., `:` on `;`, `<` on `,`)
            if showSecondaryHint, let shifted = cell.shiftedLabel {
                Text(shifted)
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.42))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 3)
                    .padding(.trailing, 5)
            }

            // Modifier latch badge ("单" / "锁") in top-right corner
            if let badge = latchState.badgeLabel {
                Text(badge)
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 3.5)
                    .padding(.vertical, 1)
                    .background(
                        Capsule(style: .continuous)
                            .fill(latchState == .locked ? Self.lockedColor : Self.stickyColor)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 2.5)
                    .padding(.trailing, 3)
            }

            Text(label)
                .font(.system(size: fontSize, weight: isFocused || latchState != .off ? .bold : .semibold, design: isModifierKey ? .rounded : .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .foregroundStyle(isFocused || latchState != .off ? Color.white : OverlayTheme.textPrimary)
                .padding(.horizontal, 2)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 41)
    }

    // MARK: - Bottom Key Legend

    private var footerLegend: some View {
        Text("↑↓←→ 选键(长按半行/顶底) · OK 输入/切修饰 · 返回 ⌫ · 主页 空格 · 菜单 ↩ · 音± 切页 · TV 退出/长按移位")
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .foregroundStyle(OverlayTheme.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.80)
            .frame(height: 16)
    }
}
