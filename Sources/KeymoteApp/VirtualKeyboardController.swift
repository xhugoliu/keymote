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
    @Published var isChineseInputMode: Bool = false
    @Published var modifierHoldKeys: [ModifierKey: KeyID]

    init(initialSnapshot: VirtualKeyboardSnapshot, modifierHoldKeys: [ModifierKey: KeyID] = [:]) {
        self.snapshot = initialSnapshot
        self.modifierHoldKeys = modifierHoldKeys
    }
}

/// Manages the built-in non-activating D-Pad Virtual Keyboard interactive tool (`ToolID.virtualKeyboard`).
/// Uses `.statusBar` panel level so it stays above full-screen apps without obscuring IME candidate popups.
final class VirtualKeyboardController: ToolRouter, @unchecked Sendable {
    private let runtime: KeymoteRuntime
    @MainActor private var config: VirtualKeyboardConfig

    @MainActor private let viewModel: VirtualKeyboardViewModel
    @MainActor private var panel: NSPanel?
    @MainActor private var engine: VirtualKeyboardEngine?
    @MainActor private var screens: [NSScreen] = []
    @MainActor private var timers: [VirtualKeyboardTimerKind: DispatchSourceTimer] = [:]
    @MainActor private var hintWorkItem: DispatchWorkItem?
    @MainActor private var inputSourceObserver: NSObjectProtocol?

    // Exact equal-margin panel geometry (equals 668 × 290 for canonical 10×5 pages, scales cleanly for custom rows × cols):
    private static func panelSize(rows: Int, cols: Int) -> NSSize {
        let clampedCols = max(1, min(cols, 16))
        let clampedRows = max(1, min(rows, 8))
        let keyWidth: CGFloat = 51
        let keyHeight: CGFloat = 39
        let spacing: CGFloat = 5
        let gridWidth = CGFloat(clampedCols) * keyWidth + CGFloat(max(0, clampedCols - 1)) * spacing
        let width = 16 + 24 + gridWidth + 13 + 60 // 668 pt when cols == 10

        let height: CGFloat
        if clampedRows > 1 {
            let primaryRows = clampedRows - 1
            let primaryHeight = CGFloat(primaryRows) * keyHeight + CGFloat(max(0, primaryRows - 1)) * spacing
            height = 16 + 24 + 16 + 11 + primaryHeight + 13 + keyHeight // 290 pt when rows == 5
        } else {
            height = 16 + 24 + 16 + 11 + keyHeight
        }
        return NSSize(width: width, height: height)
    }

    @MainActor
    init(runtime: KeymoteRuntime, config: VirtualKeyboardConfig = .rc003Default()) {
        self.runtime = runtime
        self.config = config
        let previewEngine = VirtualKeyboardEngine(config: config)
        let holdKeys: [ModifierKey: KeyID] = [
            config.backHoldModifier: config.backspaceKey,
            config.homeHoldModifier: config.spaceKey,
            config.prevPageHoldModifier: config.prevPageKey,
            config.nextPageHoldModifier: config.nextPageKey,
        ]
        self.viewModel = VirtualKeyboardViewModel(
            initialSnapshot: previewEngine.snapshot,
            modifierHoldKeys: holdKeys
        )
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

    func updateToolConfigs(gridPointer: GridPointerConfig, virtualKeyboard: VirtualKeyboardConfig) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.config = virtualKeyboard
            self.viewModel.modifierHoldKeys = [
                virtualKeyboard.backHoldModifier: virtualKeyboard.backspaceKey,
                virtualKeyboard.homeHoldModifier: virtualKeyboard.spaceKey,
                virtualKeyboard.prevPageHoldModifier: virtualKeyboard.prevPageKey,
                virtualKeyboard.nextPageHoldModifier: virtualKeyboard.nextPageKey,
            ]
            if self.engine == nil {
                self.viewModel.snapshot = VirtualKeyboardEngine(config: virtualKeyboard).snapshot
            }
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
        let badge = InputSourceManager.currentBadge()
        viewModel.inputSourceLabel = badge.shortLabel
        viewModel.isChineseInputMode = badge.isChinese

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
        let prevRows = eng.snapshot.rows
        let prevCols = eng.snapshot.cols
        let output = eng.handle(input)
        engine = eng
        viewModel.snapshot = output.snapshot

        var didDismiss = false
        for effect in output.effects {
            switch effect {
            case .performAction(let action):
                runtime.performAction(action)
                if action == .os(.switchInputSource) {
                    let badge = InputSourceManager.lastSwitchedBadge ?? InputSourceManager.currentBadge()
                    viewModel.inputSourceLabel = badge.shortLabel
                    viewModel.isChineseInputMode = badge.isChinese
                    flashHint("输入法：\(badge.localizedName)", duration: 1.0)
                }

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
                if Self.shouldDisplayHint(text, pageNames: eng.snapshot.pageNames) {
                    flashHint(text, duration: 0.95)
                }

            case .dismissed:
                didDismiss = true
            }
        }

        if didDismiss {
            closeOnMain()
            runtime.closeActiveTool()
            return
        }

        if eng.dockPosition != prevDock || eng.snapshot.rows != prevRows || eng.snapshot.cols != prevCols {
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
        let initialSize = Self.panelSize(rows: viewModel.snapshot.rows, cols: viewModel.snapshot.cols)
        let p = NSPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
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
        let rawSize = Self.panelSize(rows: viewModel.snapshot.rows, cols: viewModel.snapshot.cols)
        let size = NSSize(
            width: min(rawSize.width, max(240, visible.width - 16)),
            height: min(rawSize.height, max(120, visible.height - 16))
        )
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

    /// Suppresses high-frequency engine hints whose visual state already updates in-place
    /// (right vertical page rail, Row 4 modifier tiles, or panel dock jump).
    private static func shouldDisplayHint(_ text: String, pageNames: [String]) -> Bool {
        if pageNames.contains(text) { return false }
        if text == "已清空修饰键" || text.hasSuffix(" · 单") || text.hasSuffix(" · 锁") || text.hasSuffix(" · 释放") {
            return false
        }
        if text.hasPrefix("已移至") { return false }
        return true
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
                let badge = InputSourceManager.currentBadge()
                self?.viewModel.inputSourceLabel = badge.shortLabel
                self?.viewModel.isChineseInputMode = badge.isChinese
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

// MARK: - Compact Non-Activating Orthographic Virtual Keyboard View (Plan A: Right Vertical Page Rail)

private struct VirtualKeyboardOverlayView: View {
    @ObservedObject var viewModel: VirtualKeyboardViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let keyHeight: CGFloat = 39
    private static let gridSpacing: CGFloat = 5
    private static let railWidth: CGFloat = 60

    private static func primaryGridHeight(forRows rows: Int) -> CGFloat {
        let primaryRows = max(1, rows > 1 ? rows - 1 : 1)
        return keyHeight * CGFloat(primaryRows) + gridSpacing * CGFloat(max(0, primaryRows - 1))
    }

    var body: some View {
        let snap = viewModel.snapshot
        let primaryGridHeight = Self.primaryGridHeight(forRows: snap.rows)

        VStack(spacing: 0) {
            // 1. Top bar slot (16 pt): icon legend / swaps in-place to transient hint — zero keycap overlap
            headerSlot

            Spacer(minLength: 0)

            // 2. Primary block: N×M primary keys | 6-1-6 vertical hairline | vertical page tabs
            HStack(alignment: .top, spacing: KM.Space.xs) {
                VStack(spacing: Self.gridSpacing) {
                    ForEach(0..<max(1, snap.rows > 1 ? snap.rows - 1 : 1), id: \.self) { row in
                        keyRowView(snap: snap, row: row)
                    }
                }

                Rectangle()
                    .fill(KM.Overlay.lineSubtle)
                    .frame(width: KM.Stroke.regular, height: primaryGridHeight)

                verticalPageRail(snap: snap)
                    .frame(width: Self.railWidth, height: primaryGridHeight)
            }

            // 3. Continuous full-width 6-1-6 horizontal hairline (matching vertical divider gap 1:1)
            if snap.rows > 1 {
                Rectangle()
                    .fill(KM.Overlay.lineSubtle)
                    .frame(height: KM.Stroke.regular)
                    .padding(.vertical, KM.Space.xs)

                // 4. Bottom key strip (39 pt exact): modifier keys | 6-1-6 vertical hairline | live IME tile
                HStack(alignment: .center, spacing: KM.Space.xs) {
                    keyRowView(snap: snap, row: snap.rows - 1)

                    Rectangle()
                        .fill(KM.Overlay.lineSubtle)
                        .frame(width: KM.Stroke.regular, height: Self.keyHeight)

                    inputSourceTile
                        .frame(width: Self.railWidth, height: Self.keyHeight)
                }
            }
        }
        .padding(KM.Space.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: KM.Radius.lg, style: .continuous)
                .fill(KM.Overlay.surfaceBase)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Radius.lg, style: .continuous)
                        .strokeBorder(KM.Overlay.lineDefault, lineWidth: KM.Stroke.regular)
                )
        )
        .shadow(
            color: KM.Shadow.panelColor,
            radius: KM.Shadow.panelRadius,
            y: KM.Shadow.panelY
        )
        .padding(KM.Space.sm)
        .animation(KM.Motion.easeOut(KM.Motion.instant, reduceMotion: reduceMotion), value: snap.cursorCellIndex)
        .animation(KM.Motion.easeOut(KM.Motion.snappy, reduceMotion: reduceMotion), value: snap.pageIndex)
        .animation(KM.Motion.easeOut(KM.Motion.snappy, reduceMotion: reduceMotion), value: viewModel.hintText)
        .animation(KM.Motion.easeOut(KM.Motion.snappy, reduceMotion: reduceMotion), value: viewModel.isChineseInputMode)
    }

    // MARK: - Right Vertical Page Rail (1:1 Spatial Mapping to Physical Right-Side Vol+ / Vol- Rocker)

    private func verticalPageRail(snap: VirtualKeyboardSnapshot) -> some View {
        let dense = snap.pageNames.count > 6
        return VStack(spacing: dense ? 2 : 3) {
            ForEach(Array(snap.pageNames.enumerated()), id: \.offset) { idx, name in
                let isSelected = idx == snap.pageIndex
                Text(name)
                    .font(dense ? KM.TypeScale.caption(isSelected ? .semibold : .regular) : KM.TypeScale.label(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? KM.Overlay.emphasisInk : KM.Overlay.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .padding(.horizontal, 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                            .fill(isSelected ? KM.Overlay.emphasisFill : Color.clear)
                    )
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                .fill(KM.Overlay.surfaceWell)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                        .strokeBorder(KM.Overlay.lineSubtle, lineWidth: KM.Stroke.hairline)
                )
        )
    }

    // MARK: - Bottom-Right Live macOS Input Source Tile (Flush with Row 4 Modifiers)

    private var inputSourceTile: some View {
        let isChinese = viewModel.isChineseInputMode
        return ZStack {
            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                .fill(isChinese ? KM.Overlay.emphasisFill : KM.Overlay.surfaceWell)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                        .strokeBorder(
                            isChinese ? KM.Overlay.emphasisFill : KM.Overlay.lineDefault,
                            lineWidth: KM.Stroke.hairline
                        )
                )

            // Top-left Menu-hold SVG cue echoing `< / ⌂ / + / −` on Row 4 left modifiers
            RC003KeyIcon(key: .menu, size: 9.5)
                .foregroundStyle(isChinese ? KM.Overlay.emphasisInk.opacity(0.45) : KM.Overlay.inkMuted)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, 2.5)
                .padding(.leading, 3.5)

            Text(viewModel.inputSourceLabel)
                .font(KM.TypeScale.label(.semibold, mono: !isChinese))
                .foregroundStyle(isChinese ? KM.Overlay.emphasisInk : KM.Overlay.inkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.80)
                .padding(.horizontal, 4)
        }
    }

    // MARK: - 10-Column Orthographic Key Row

    private func keyRowView(snap: VirtualKeyboardSnapshot, row: Int) -> some View {
        HStack(spacing: Self.gridSpacing) {
            ForEach(0..<snap.cols, id: \.self) { col in
                let idx = row * snap.cols + col
                if idx < snap.cells.count {
                    let cell = snap.cells[idx]
                    if cell.isEmpty {
                        Color.clear
                            .frame(maxWidth: .infinity)
                            .frame(height: Self.keyHeight)
                    } else {
                        keyTile(
                            cell: cell,
                            isFocused: row == snap.cursorRow && col == snap.cursorCol,
                            isPressed: snap.pressedCellIndex == idx,
                            shiftActive: snap.isShiftActive,
                            modifierStates: snap.modifierStates,
                            isSystemRightZone: snap.pageName == "系统" && row < snap.rows - 1 && col >= 5
                        )
                    }
                }
            }
        }
    }

    private func keyTile(
        cell: VirtualKeyboardCell,
        isFocused: Bool,
        isPressed: Bool,
        shiftActive: Bool,
        modifierStates: [ModifierKey: ModifierLatchState],
        isSystemRightZone: Bool = false
    ) -> some View {
        let latchState: ModifierLatchState = {
            if case .control(.modifier(let mod)) = cell.kind {
                return modifierStates[mod] ?? .off
            }
            return .off
        }()

        let isModifierKey: Bool = {
            if case .control(.modifier) = cell.kind { return true }
            return false
        }()

        let isControlKey: Bool = {
            switch cell.kind {
            case .control(.clearModifiers), .control(.cycleDockPosition), .control(.switchMonitor), .control(.dismiss):
                return true
            case .action(.input(.mediaKey), _), .action(.os, _):
                return true
            default:
                return false
            }
        }()

        let isPairMacro: Bool = {
            if case .action(.macro(let macro), _) = cell.kind {
                return macro.isAutoCenterPair
            }
            return false
        }()

        let isEditShortcut: Bool = {
            if case .action(.input(.keyChord(let chord)), _) = cell.kind {
                return chord.modifiers.contains(.leftCommand) || chord.modifiers.contains(.rightCommand)
            }
            return false
        }()

        let isNumpadDigit: Bool = {
            if case .action(.input(.keyChord(let chord)), _) = cell.kind,
               chord.modifiers.isEmpty,
               let k = chord.key {
                switch k {
                case .keypad0, .keypad1, .keypad2, .keypad3, .keypad4,
                     .keypad5, .keypad6, .keypad7, .keypad8, .keypad9:
                    return true
                default:
                    return false
                }
            }
            return false
        }()

        let isInverted = (isFocused || isPressed) && latchState == .off
        let latchSignal: Color? = switch latchState {
        case .sticky: KM.Overlay.signalSticky
        case .locked: KM.Overlay.signalLocked
        case .off: nil
        }

        let fillColor: Color = {
            if let signal = latchSignal {
                if isPressed { return signal.opacity(0.42) }
                return signal.opacity(isFocused ? 0.34 : 0.18)
            }
            if isPressed {
                return KM.Overlay.emphasisPressed
            }
            if isFocused {
                return KM.Overlay.emphasisFill
            }
            if isSystemRightZone || isPairMacro {
                return KM.Overlay.surfaceZoneAlt
            }
            if isNumpadDigit || isEditShortcut {
                return KM.Overlay.surfaceWellActive
            }
            if isModifierKey || isControlKey {
                return KM.Overlay.surfaceWell
            }
            return KM.Overlay.surfaceTile
        }()

        let borderColor: Color = {
            if isFocused {
                return KM.Overlay.lineFocus
            }
            if let signal = latchSignal {
                return signal.opacity(0.82)
            }
            if isPressed {
                return KM.Overlay.emphasisPressed
            }
            if isSystemRightZone || isPairMacro {
                return KM.Overlay.lineStrong.opacity(0.65)
            }
            return isModifierKey ? KM.Overlay.lineSubtle : KM.Overlay.lineDefault
        }()

        let borderWidth: CGFloat = {
            if isFocused && latchState != .off { return KM.Stroke.emphasis }
            if isFocused || latchState != .off { return KM.Stroke.regular }
            return KM.Stroke.hairline
        }()

        let primaryInk: Color = isInverted ? KM.Overlay.emphasisInk : KM.Overlay.inkPrimary
        let secondaryInk: Color = isInverted ? KM.Overlay.emphasisInk.opacity(0.58) : KM.Overlay.inkSecondary
        let mutedInk: Color = isInverted ? KM.Overlay.emphasisInk.opacity(0.50) : KM.Overlay.inkMuted

        let chineseMode = viewModel.isChineseInputMode
        let label = cell.displayLabel(shiftActive: shiftActive, chineseMode: chineseMode)
        let secondaryHint = cell.secondaryHintLabel(shiftActive: shiftActive, chineseMode: chineseMode)
        let holdPhysicalKey: KeyID? = {
            if case .control(.modifier(let mod)) = cell.kind {
                return viewModel.modifierHoldKeys[mod]
            }
            return nil
        }()

        let keyWeight: Font.Weight = (isFocused || latchState != .off) ? .semibold : .medium
        let useMono = !isModifierKey && label.allSatisfy { $0.isASCII }
        let labelFont: Font = {
            if label.count >= 4 { return KM.TypeScale.caption(keyWeight, mono: useMono) }
            if label.count == 3 { return KM.TypeScale.label(keyWeight, mono: useMono) }
            if label.count == 2 { return KM.TypeScale.body(keyWeight, mono: useMono) }
            return KM.TypeScale.keyGlyph(keyWeight, mono: true)
        }()

        return ZStack {
            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                .fill(fillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: borderWidth)
                )

            // Physical-hold shortcut icon on Row 4 left modifiers (canonical RC003 SVG)
            if let holdPhysicalKey {
                RC003KeyIcon(key: holdPhysicalKey, size: 9.5)
                    .foregroundStyle(latchState != .off ? KM.Overlay.inkPrimary.opacity(0.75) : mutedInk)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, 2.5)
                    .padding(.leading, 3.5)
            }

            // Secondary shifted symbol preview in top-right for dual-symbol ANSI keys
            if let shifted = secondaryHint {
                Text(shifted)
                    .font(KM.TypeScale.micro(.regular, mono: true))
                    .foregroundStyle(secondaryInk)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 2.5)
                    .padding(.trailing, 4.5)
            }

            // Paired auto-center macro badge ("↔") in top-right corner (monochrome architectural cue)
            if isPairMacro {
                Text("↔")
                    .font(KM.TypeScale.micro(.semibold))
                    .foregroundStyle(secondaryInk)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 2.5)
                    .padding(.trailing, 4)
            }

            // Restrained micro-signal latch badge ("单" / "锁") in top-right corner
            if let badge = latchState.badgeLabel, let signal = latchSignal {
                Text(badge)
                    .font(KM.TypeScale.micro(.bold))
                    .foregroundStyle(KM.Overlay.emphasisInk)
                    .padding(.horizontal, 3.5)
                    .padding(.vertical, 0.5)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(signal)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 2.5)
                    .padding(.trailing, 3)
            }

            Text(label)
                .font(labelFont)
                .lineLimit(1)
                .minimumScaleFactor(0.74)
                .foregroundStyle(primaryInk)
                .padding(.horizontal, 2)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 39)
    }

    // MARK: - Top Key Legend / In-Place Transient Hint Slot

    private var headerSlot: some View {
        ZStack {
            if let hint = viewModel.hintText {
                Text(hint)
                    .font(KM.TypeScale.label(.medium))
                    .foregroundStyle(KM.Overlay.inkPrimary)
                    .lineLimit(1)
                    .transition(.opacity)
            } else {
                HStack(spacing: KM.Space.xs) {
                    RC003LegendSegment([.up, .down, .left, .right], label: "选键", iconSize: 10.5)
                    RC003LegendDot()
                    RC003LegendSegment([.ok], label: "输入", iconSize: 10.5)
                    RC003LegendDot()
                    RC003LegendSegment([.back], label: "⌫", iconSize: 10.5)
                    RC003LegendDot()
                    RC003LegendSegment([.home], label: "空格", iconSize: 10.5)
                    RC003LegendDot()
                    RC003LegendSegment([.menu], label: "↩/长按中英", iconSize: 10.5)
                    RC003LegendDot()
                    RC003LegendSegment([.volUp, .volDown], label: "翻页", iconSize: 10.5)
                    RC003LegendDot()
                    RC003LegendSegment([.tv], label: "退/长按移位", iconSize: 10.5)
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 16)
    }
}
