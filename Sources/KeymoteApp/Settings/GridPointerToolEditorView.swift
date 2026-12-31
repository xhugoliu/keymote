import KeymoteCore
import SwiftUI

/// Visual topology, interactive crop preview, action-cycle, and physical-key editor
/// for the built-in Grid Pointer tool (`ToolID.gridPointer`).
struct GridPointerToolEditorView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let palette: KM.PopoverPalette

    private static var previewBaseRegion: GridRegion {
        SettingsViewModel.gridPreviewBaseRegion
    }

    private var grid: GridPointerConfig {
        viewModel.draft.gridPointer
    }

    private var previewEngine: GridPointerEngine {
        viewModel.gridPreviewEngine
    }

    private var leafReached: Bool {
        viewModel.gridPreviewLeafReached
    }

    var body: some View {
        KMScrollView(palette: palette) {
            VStack(alignment: .leading, spacing: KM.Space.lg) {
                interactivePreviewCard
                levelsEditorCard
                previewGroupsCard
                actionCycleCard
                displayAndKeysCard
                ToolFallbackKeysCard(
                    toolID: .gridPointer,
                    viewModel: viewModel,
                    palette: palette
                )
            }
            .padding(.horizontal, KM.Space.xl)
            .padding(.vertical, KM.Space.lg)
        }
        .onAppear {
            viewModel.resetGridPreview()
        }
        .onChange(of: viewModel.draft.gridPointer) { _, _ in
            viewModel.resetGridPreview()
        }
    }

    private func resetPreviewEngine() {
        viewModel.resetGridPreview()
    }

    // MARK: - 1. Interactive Live Preview & Presets

    private var interactivePreviewCard: some View {
        let res = grid.totalSubdivisionResolution
        let totalCells = Int64(res.cols) * Int64(res.rows)
        let resBadge = L10n.tr("gridEditor.preview.resolution", res.cols, res.rows, formatLargeCount(totalCells))

        return KMSectionCard(
            title: L10n.tr("gridEditor.preview.title"),
            badge: resBadge,
            subtitle: L10n.tr("gridEditor.preview.subtitle"),
            palette: palette,
            headerAccessory: {
                HStack(spacing: KM.Space.xs) {
                    Button(L10n.tr("gridEditor.preview.undo")) {
                        if leafReached {
                            resetPreviewEngine()
                        } else {
                            var eng = previewEngine
                            if !eng.history.isEmpty {
                                _ = eng.handleKeyDown(eng.config.undoKey)
                                viewModel.gridPreviewEngine = eng
                            }
                        }
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .disabled(!leafReached && previewEngine.history.isEmpty)

                    Button(L10n.tr("gridEditor.preview.reset")) {
                        resetPreviewEngine()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .disabled(!leafReached && previewEngine.history.isEmpty)
                }
            }
        ) {
            VStack(alignment: .leading, spacing: KM.Space.md) {
                // Dark high-contrast interactive mini-screen canvas matching real GridPointerOverlayView
                gridPreviewCanvas
                    .frame(height: 224)

                // Status bar under canvas
                HStack(spacing: KM.Space.sm) {
                    if leafReached {
                        Text(L10n.tr("gridEditor.preview.leafReached", res.cols, res.rows))
                            .font(KM.TypeScale.caption(.medium, mono: true))
                            .foregroundStyle(palette.inkPrimary)
                    } else if let step = previewEngine.currentDisplayStep {
                        let stepText = L10n.tr("gridEditor.preview.step", step.levelIndex + 1, step.totalLevels)
                        let stageSuffix: String = {
                            if step.levelIndex < grid.levels.count, case .combo = grid.levels[step.levelIndex] {
                                let st = previewEngine.stage == 0
                                    ? L10n.tr("gridEditor.preview.stage0")
                                    : L10n.tr("gridEditor.preview.stage1")
                                return " · \(st)"
                            }
                            return ""
                        }()
                        Text(L10n.tr("gridEditor.preview.clickHint", "\(stepText) (\(step.cols)×\(step.rows))\(stageSuffix)"))
                            .font(KM.TypeScale.caption(.regular, mono: true))
                            .foregroundStyle(palette.inkSecondary)
                    }
                    Spacer()
                }

                Rectangle()
                    .fill(palette.line)
                    .frame(height: KM.Stroke.hairline)

                // One-click topology presets (dedicated full-width row so 4 presets never crowd at 940pt min width)
                VStack(alignment: .leading, spacing: KM.Space.xs) {
                    Text(L10n.tr("gridEditor.presets.title"))
                        .font(KM.TypeScale.caption(.medium))
                        .foregroundStyle(palette.inkSecondary)

                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: KM.Space.xs), count: 4),
                        spacing: KM.Space.xs
                    ) {
                        presetButton(
                            L10n.tr("gridEditor.presets.default6"),
                            preset: GridPointerConfig.rc003Default()
                        )
                        presetButton(
                            L10n.tr("gridEditor.presets.fast4"),
                            preset: GridPointerConfig.fast4LevelPreset()
                        )
                        presetButton(
                            L10n.tr("gridEditor.presets.precision8"),
                            preset: GridPointerConfig.precision8LevelPreset()
                        )
                        presetButton(
                            L10n.tr("gridEditor.presets.combo3"),
                            preset: GridPointerConfig.combo4x4Preset()
                        )
                    }
                }
            }
        }
    }

    private func presetButton(_ title: String, preset: GridPointerConfig) -> some View {
        let isMatch = (grid.levels == preset.levels && grid.previewGroups == preset.previewGroups)
        return Button {
            viewModel.mutate { profile in
                profile.gridPointer.levels = preset.levels
                profile.gridPointer.previewGroups = preset.previewGroups
            }
            viewModel.selectedGridLevelIndex = 0
        } label: {
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(KMMonochromeButtonStyle(palette: palette, prominent: isMatch, compact: true))
    }

    private var gridPreviewCanvas: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let base = Self.previewBaseRegion
            let r = previewEngine.region
            let activeRect = CGRect(
                x: CGFloat((r.x - base.x) / base.width) * w,
                y: CGFloat((r.y - base.y) / base.height) * h,
                width: CGFloat(r.width / base.width) * w,
                height: CGFloat(r.height / base.height) * h
            )

            ZStack {
                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                    .fill(KM.Overlay.surfaceBase)
                    .overlay(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .strokeBorder(palette.lineStrong, lineWidth: KM.Stroke.hairline)
                    )

                Canvas { ctx, _ in
                    // Dim outside cropped region
                    if !previewEngine.history.isEmpty || leafReached {
                        ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .color(Color.black.opacity(0.35)))
                        ctx.fill(Path(activeRect), with: .color(KM.Overlay.gridZoomTint))
                    }

                    // Active region border
                    ctx.stroke(
                        Path(activeRect),
                        with: .color(KM.Overlay.gridMajor),
                        style: StrokeStyle(lineWidth: 1.2)
                    )

                    // Optional diagonals (single-step levels match live GridPointerOverlayView)
                    if grid.showDiagonals && (leafReached || (previewEngine.currentDisplayStep?.subGridDepth ?? 1) == 1) {
                        var diag = Path()
                        diag.move(to: CGPoint(x: activeRect.minX, y: activeRect.minY))
                        diag.addLine(to: CGPoint(x: activeRect.maxX, y: activeRect.maxY))
                        diag.move(to: CGPoint(x: activeRect.maxX, y: activeRect.minY))
                        diag.addLine(to: CGPoint(x: activeRect.minX, y: activeRect.maxY))
                        ctx.stroke(diag, with: .color(KM.Overlay.gridDiagonal), style: StrokeStyle(lineWidth: 0.75))
                    }

                    if leafReached {
                        let cx = activeRect.midX
                        let cy = activeRect.midY
                        var cross = Path()
                        cross.move(to: CGPoint(x: cx - 8, y: cy))
                        cross.addLine(to: CGPoint(x: cx + 8, y: cy))
                        cross.move(to: CGPoint(x: cx, y: cy - 8))
                        cross.addLine(to: CGPoint(x: cx, y: cy + 8))
                        ctx.stroke(cross, with: .color(KM.Overlay.emphasisFill), style: StrokeStyle(lineWidth: 1.6))
                        let dot = CGRect(x: cx - 3.5, y: cy - 3.5, width: 7, height: 7)
                        ctx.fill(Path(ellipseIn: dot), with: .color(KM.Overlay.emphasisFill))
                        return
                    }

                    guard let step = previewEngine.currentDisplayStep else { return }
                    let rows = max(1, step.rows)
                    let cols = max(1, step.cols)
                    let cellW = activeRect.width / CGFloat(cols)
                    let cellH = activeRect.height / CGFloat(rows)

                    // Hierarchical grid lines matching live GridPointerOverlayView
                    if grid.showGrid {
                        let majorRowStep = max(1, rows / max(1, step.baseRows))
                        let majorColStep = max(1, cols / max(1, step.baseCols))
                        let midRowStep = max(1, majorRowStep / max(1, step.baseRows))
                        let midColStep = max(1, majorColStep / max(1, step.baseCols))
                        for c in 1..<cols {
                            let x = activeRect.minX + CGFloat(c) * cellW
                            var line = Path()
                            line.move(to: CGPoint(x: x, y: activeRect.minY))
                            line.addLine(to: CGPoint(x: x, y: activeRect.maxY))
                            if step.subGridDepth > 1 {
                                if c % majorColStep == 0 {
                                    ctx.stroke(line, with: .color(KM.Overlay.gridMajor), style: StrokeStyle(lineWidth: 1.1))
                                } else if step.subGridDepth >= 3 && c % midColStep == 0 {
                                    ctx.stroke(line, with: .color(KM.Overlay.gridMid), style: StrokeStyle(lineWidth: 0.85))
                                } else {
                                    ctx.stroke(line, with: .color(step.subGridDepth >= 3 ? KM.Overlay.gridFine : KM.Overlay.gridMid), style: StrokeStyle(lineWidth: 0.6))
                                }
                            } else {
                                ctx.stroke(line, with: .color(KM.Overlay.gridMajor), style: StrokeStyle(lineWidth: 1.0))
                            }
                        }
                        for row in 1..<rows {
                            let y = activeRect.minY + CGFloat(row) * cellH
                            var line = Path()
                            line.move(to: CGPoint(x: activeRect.minX, y: y))
                            line.addLine(to: CGPoint(x: activeRect.maxX, y: y))
                            if step.subGridDepth > 1 {
                                if row % majorRowStep == 0 {
                                    ctx.stroke(line, with: .color(KM.Overlay.gridMajor), style: StrokeStyle(lineWidth: 1.1))
                                } else if step.subGridDepth >= 3 && row % midRowStep == 0 {
                                    ctx.stroke(line, with: .color(KM.Overlay.gridMid), style: StrokeStyle(lineWidth: 0.85))
                                } else {
                                    ctx.stroke(line, with: .color(step.subGridDepth >= 3 ? KM.Overlay.gridFine : KM.Overlay.gridMid), style: StrokeStyle(lineWidth: 0.6))
                                }
                            } else {
                                ctx.stroke(line, with: .color(KM.Overlay.gridMajor), style: StrokeStyle(lineWidth: 1.0))
                            }
                        }
                    }

                    // Center crosshair dot showing exact direct-click target
                    let centerDot = CGRect(x: activeRect.midX - 2.5, y: activeRect.midY - 2.5, width: 5, height: 5)
                    ctx.fill(Path(ellipseIn: centerDot), with: .color(KM.Overlay.inkPrimary))
                    ctx.stroke(Path(ellipseIn: centerDot), with: .color(KM.Overlay.glyphHalo), lineWidth: 0.9)

                    // Unified solid RC003 triangles (exact geometry of GridPointerOverlayView & rc003-{up,down,left,right}.svg)
                    let charLen = max(1, step.labels.first?.count ?? 1)
                    let widthBound = cellW / max(1.6, CGFloat(charLen) * 1.12)
                    let heightRatio: CGFloat = switch charLen {
                    case 2: 0.44
                    case 3...: 0.36
                    default: 0.38
                    }
                    let glyphSize = min(22, max(7.0, min(widthBound, cellH * heightRatio)))

                    for row in 0..<rows {
                        for col in 0..<cols {
                            let idx = row * cols + col
                            guard idx < step.labels.count else { continue }
                            let label = step.labels[idx]
                            guard !label.isEmpty else { continue }
                            let center = CGPoint(
                                x: activeRect.minX + (CGFloat(col) + 0.5) * cellW,
                                y: activeRect.minY + (CGFloat(row) + 0.5) * cellH
                            )
                            if let directionKeys = RC003DirectionGlyphs.directionKeys(from: label) {
                                RC003DirectionGlyphs.drawTriangleSequence(
                                    in: &ctx,
                                    keys: directionKeys,
                                    center: center,
                                    glyphSize: glyphSize
                                )
                            } else {
                                let text = Text(label.uppercased())
                                    .font(.system(size: glyphSize, weight: .semibold, design: .monospaced))
                                    .foregroundColor(KM.Overlay.inkPrimary)
                                ctx.draw(text, at: center, anchor: .center)
                            }
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onEnded { value in
                            handlePreviewTap(at: value.location, canvasSize: geo.size, activeRect: activeRect)
                        }
                )
            }
        }
    }

    private func handlePreviewTap(at location: CGPoint, canvasSize: CGSize, activeRect: CGRect) {
        if leafReached {
            resetPreviewEngine()
            return
        }
        guard activeRect.contains(location),
              let step = previewEngine.currentDisplayStep,
              previewEngine.levelIndex < grid.levels.count else {
            return
        }

        let relX = (location.x - activeRect.minX) / max(1, activeRect.width)
        let relY = (location.y - activeRect.minY) / max(1, activeRect.height)

        var eng = previewEngine
        let level = grid.levels[eng.levelIndex]
        let keyToPress: KeyID?

        switch level {
        case .single(let spec):
            let c = max(0, min(spec.cols - 1, Int(relX * CGFloat(spec.cols))))
            let r = max(0, min(spec.rows - 1, Int(relY * CGFloat(spec.rows))))
            let idx = r * spec.cols + c
            keyToPress = idx < spec.keys.count ? spec.keys[idx] : nil

        case .combo(let s0, let s1):
            if eng.stage == 0 {
                let c = max(0, min(s0.keys.count - 1, Int(relX * CGFloat(max(1, step.cols)))))
                keyToPress = c < s0.keys.count ? s0.keys[c] : nil
            } else {
                let r = max(0, min(s1.keys.count - 1, Int(relY * CGFloat(max(1, step.rows)))))
                keyToPress = r < s1.keys.count ? s1.keys[r] : nil
            }
        }

        guard let key = keyToPress else { return }
        let outcome = eng.handleKeyDown(key)
        viewModel.gridPreviewEngine = eng
        if case .execute = outcome {
            viewModel.gridPreviewLeafReached = true
        }
    }

    // MARK: - 2. Subdivision Levels Editor

    private var levelsEditorCard: some View {
        let levels = grid.levels
        let safeIndex = max(0, min(viewModel.selectedGridLevelIndex, max(0, levels.count - 1)))

        return KMSectionCard(
            title: L10n.tr("gridEditor.levels.title"),
            badge: "\(levels.count)",
            subtitle: L10n.tr("gridEditor.levels.subtitle"),
            palette: palette,
            headerAccessory: {
                Button(L10n.tr("gridEditor.levels.addLevel")) {
                    viewModel.mutate { profile in
                        let newLevel = profile.gridPointer.levels.last ?? .single(GridPointerConfig.defaultQuadStage)
                        profile.gridPointer.levels.append(newLevel)
                    }
                    viewModel.selectedGridLevelIndex = max(0, viewModel.draft.gridPointer.levels.count - 1)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
            }
        ) {
            VStack(alignment: .leading, spacing: KM.Space.md) {
                // Horizontal level selector chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: KM.Space.xxs) {
                        ForEach(Array(levels.enumerated()), id: \.offset) { idx, level in
                            let selected = (idx == safeIndex)
                            Button {
                                viewModel.selectedGridLevelIndex = idx
                            } label: {
                                HStack(spacing: KM.Space.xxs) {
                                    Text(L10n.tr("gridEditor.levels.levelLabel", idx + 1))
                                        .font(KM.TypeScale.caption(selected ? .semibold : .medium))
                                        .foregroundStyle(selected ? palette.activeInk : palette.inkPrimary)
                                    Text(levelDimBadge(level))
                                        .font(KM.TypeScale.micro(.medium, mono: true))
                                        .foregroundStyle(selected ? palette.activeInk.opacity(0.74) : palette.inkMuted)
                                }
                                .padding(.horizontal, KM.Space.sm)
                                .padding(.vertical, KM.Space.xs)
                                .background(
                                    RoundedRectangle(cornerRadius: KM.Layout.tabBarInnerRadius, style: .continuous)
                                        .fill(selected ? palette.activeFill : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(KM.Layout.tabBarInset)
                    .background(
                        RoundedRectangle(cornerRadius: KM.Layout.tabBarOuterRadius, style: .continuous)
                            .fill(palette.canvas)
                            .overlay(
                                RoundedRectangle(cornerRadius: KM.Layout.tabBarOuterRadius, style: .continuous)
                                    .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                            )
                    )
                }

                if safeIndex < levels.count {
                    selectedLevelEditor(index: safeIndex, level: levels[safeIndex], totalCount: levels.count)
                }
            }
        }
    }

    private func levelDimBadge(_ level: GridLevelSpec) -> String {
        switch level {
        case .single(let s):
            return "\(s.cols)×\(s.rows)"
        case .combo(let s0, let s1):
            return "\(s0.cols)×\(s1.rows)C"
        }
    }

    private enum GridLevelMode: String, CaseIterable, Hashable {
        case single
        case combo

        var title: String {
            switch self {
            case .single: return L10n.tr("gridEditor.levels.modeSingle")
            case .combo: return L10n.tr("gridEditor.levels.modeCombo")
            }
        }
    }

    @ViewBuilder
    private func selectedLevelEditor(index: Int, level: GridLevelSpec, totalCount: Int) -> some View {
        let currentMode: GridLevelMode = {
            switch level {
            case .single: return .single
            case .combo: return .combo
            }
        }()

        VStack(alignment: .leading, spacing: KM.Space.md) {
            // Level mode + reorder + duplicate + delete bar
            HStack(spacing: KM.Space.sm) {
                KMSegmentedControl(
                    options: GridLevelMode.allCases,
                    selection: Binding<GridLevelMode>(
                        get: { currentMode },
                        set: { newMode in
                            guard newMode != currentMode else { return }
                            viewModel.mutate { profile in
                                guard index < profile.gridPointer.levels.count else { return }
                                switch newMode {
                                case .single:
                                    profile.gridPointer.levels[index] = .single(GridPointerConfig.defaultQuadStage)
                                case .combo:
                                    profile.gridPointer.levels[index] = GridPointerConfig.defaultComboLevel
                                }
                            }
                        }
                    ),
                    palette: palette,
                    title: \.title
                )
                .frame(width: 220)

                Spacer()

                Button {
                    guard index > 0 else { return }
                    viewModel.mutate { $0.gridPointer.levels.swapAt(index, index - 1) }
                    viewModel.selectedGridLevelIndex = index - 1
                } label: {
                    Image(systemName: "arrow.left")
                        .font(KM.TypeScale.caption(.medium))
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .disabled(index == 0)

                Button {
                    guard index + 1 < totalCount else { return }
                    viewModel.mutate { $0.gridPointer.levels.swapAt(index, index + 1) }
                    viewModel.selectedGridLevelIndex = index + 1
                } label: {
                    Image(systemName: "arrow.right")
                        .font(KM.TypeScale.caption(.medium))
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .disabled(index + 1 >= totalCount)

                Button(L10n.tr("gridEditor.levels.duplicate")) {
                    viewModel.mutate { profile in
                        guard index < profile.gridPointer.levels.count else { return }
                        let copy = profile.gridPointer.levels[index]
                        profile.gridPointer.levels.insert(copy, at: index + 1)
                    }
                    viewModel.selectedGridLevelIndex = index + 1
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                Button(L10n.tr("gridEditor.levels.delete")) {
                    viewModel.mutate { profile in
                        guard profile.gridPointer.levels.count > 1, index < profile.gridPointer.levels.count else { return }
                        profile.gridPointer.levels.remove(at: index)
                    }
                    viewModel.selectedGridLevelIndex = max(0, min(index, viewModel.draft.gridPointer.levels.count - 1))
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                .disabled(totalCount <= 1)
            }

            switch level {
            case .single(let stage):
                gridStageEditor(
                    title: nil,
                    stage: stage,
                    coalescePrefix: "gp.lvl.\(index)"
                ) { updatedStage in
                    viewModel.mutate(coalesceKey: "gp.lvl.\(index).stage") { profile in
                        guard index < profile.gridPointer.levels.count else { return }
                        profile.gridPointer.levels[index] = .single(updatedStage)
                    }
                }

            case .combo(let stage0, let stage1):
                VStack(alignment: .leading, spacing: KM.Space.md) {
                    gridStageEditor(
                        title: L10n.tr("gridEditor.levels.stage0Title"),
                        stage: stage0,
                        coalescePrefix: "gp.lvl.\(index).s0"
                    ) { updated in
                        viewModel.mutate(coalesceKey: "gp.lvl.\(index).s0") { profile in
                            guard index < profile.gridPointer.levels.count,
                                  case .combo(_, let currentS1) = profile.gridPointer.levels[index] else { return }
                            profile.gridPointer.levels[index] = .combo(stage0: updated, stage1: currentS1)
                        }
                    }

                    gridStageEditor(
                        title: L10n.tr("gridEditor.levels.stage1Title"),
                        stage: stage1,
                        coalescePrefix: "gp.lvl.\(index).s1"
                    ) { updated in
                        viewModel.mutate(coalesceKey: "gp.lvl.\(index).s1") { profile in
                            guard index < profile.gridPointer.levels.count,
                                  case .combo(let currentS0, _) = profile.gridPointer.levels[index] else { return }
                            profile.gridPointer.levels[index] = .combo(stage0: currentS0, stage1: updated)
                        }
                    }
                }
            }
        }
        .padding(KM.Space.md)
        .background(
            RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                .fill(palette.canvas)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                        .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                )
        )
    }

    @ViewBuilder
    private func gridStageEditor(
        title: String?,
        stage: GridStageSpec,
        coalescePrefix: String,
        onChange: @escaping @MainActor (GridStageSpec) -> Void
    ) -> some View {
        let maxRowsAllowed = max(1, min(13, 13 / max(1, stage.cols)))
        let maxColsAllowed = max(1, min(13, 13 / max(1, stage.rows)))
        let duplicateKeys = findDuplicateKeys(in: stage.keys)

        VStack(alignment: .leading, spacing: KM.Space.sm) {
            HStack(spacing: KM.Space.md) {
                if let title {
                    Text(title)
                        .font(KM.TypeScale.label(.semibold))
                        .foregroundStyle(palette.inkPrimary)
                }

                HStack(spacing: KM.Space.xs) {
                    Text(L10n.tr("gridEditor.levels.rows"))
                        .font(KM.TypeScale.caption(.medium))
                        .foregroundStyle(palette.inkSecondary)
                    KMStepperPill(
                        value: Binding<Int>(
                            get: { stage.rows },
                            set: { newRows in
                                onChange(stage.resized(rows: newRows, cols: stage.cols))
                            }
                        ),
                        range: 1...maxRowsAllowed,
                        step: 1,
                        unit: "",
                        palette: palette
                    )
                }

                HStack(spacing: KM.Space.xs) {
                    Text(L10n.tr("gridEditor.levels.cols"))
                        .font(KM.TypeScale.caption(.medium))
                        .foregroundStyle(palette.inkSecondary)
                    KMStepperPill(
                        value: Binding<Int>(
                            get: { stage.cols },
                            set: { newCols in
                                onChange(stage.resized(rows: stage.rows, cols: newCols))
                            }
                        ),
                        range: 1...maxColsAllowed,
                        step: 1,
                        unit: "",
                        palette: palette
                    )
                }

                Spacer()

                if stage.rows == 2 && stage.cols == 2 {
                    Button {
                        onChange(GridPointerConfig.defaultQuadStage)
                    } label: {
                        HStack(spacing: KM.Space.xxs) {
                            HStack(spacing: 1) {
                                RC003KeyIcon(key: .up, size: 10)
                                RC003KeyIcon(key: .right, size: 10)
                                RC003KeyIcon(key: .left, size: 10)
                                RC003KeyIcon(key: .down, size: 10)
                            }
                            Text(L10n.tr("gridEditor.levels.fillArrows"))
                        }
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                }
            }

            if !duplicateKeys.isEmpty {
                HStack(spacing: KM.Space.xs) {
                    Circle()
                        .fill(palette.warning)
                        .frame(width: 5, height: 5)
                    Text(L10n.tr("gridEditor.levels.duplicateKeyWarn"))
                        .font(KM.TypeScale.micro(.medium))
                        .foregroundStyle(palette.warning)
                }
            } else {
                Text(L10n.tr("gridEditor.levels.cellMappingHint"))
                    .font(KM.TypeScale.micro(.regular))
                    .foregroundStyle(palette.inkMuted)
            }

            // Visual rows × cols cell mapping grid (scrolls horizontally when cols > 4 so pickers never crush)
            Group {
                if stage.cols > 4 {
                    ScrollView(.horizontal, showsIndicators: true) {
                        stageCellsGrid(stage: stage, duplicateKeys: duplicateKeys, fixedCellWidth: 120, onChange: onChange)
                    }
                } else {
                    stageCellsGrid(stage: stage, duplicateKeys: duplicateKeys, fixedCellWidth: nil, onChange: onChange)
                }
            }
        }
    }

    private func stageCellsGrid(
        stage: GridStageSpec,
        duplicateKeys: Set<KeyID>,
        fixedCellWidth: CGFloat?,
        onChange: @escaping @MainActor (GridStageSpec) -> Void
    ) -> some View {
        VStack(spacing: KM.Space.xs) {
            ForEach(0..<stage.rows, id: \.self) { row in
                HStack(spacing: KM.Space.xs) {
                    ForEach(0..<stage.cols, id: \.self) { col in
                        let idx = row * stage.cols + col
                        let cellKey = idx < stage.keys.count ? stage.keys[idx] : .up
                        let cellLabel = idx < stage.labels.count ? stage.labels[idx] : ""
                        let isDup = duplicateKeys.contains(cellKey)

                        VStack(spacing: KM.Space.xxs) {
                            RC003KeyPicker(
                                selection: Binding<KeyID>(
                                    get: { cellKey },
                                    set: { newKey in
                                        var next = stage
                                        if idx < next.keys.count {
                                            next.keys[idx] = newKey
                                        }
                                        onChange(next)
                                    }
                                ),
                                palette: palette
                            )

                            HStack(spacing: KM.Space.xxs) {
                                if let dirKeys = RC003DirectionGlyphs.directionKeys(from: cellLabel) {
                                    HStack(spacing: 1) {
                                        ForEach(Array(dirKeys.enumerated()), id: \.offset) { _, dk in
                                            RC003KeyIcon(key: dk, size: 11)
                                                .foregroundStyle(palette.inkPrimary)
                                        }
                                    }
                                    .padding(.horizontal, KM.Space.xs)
                                    .frame(height: KM.Layout.settingsControlHeight)
                                    .background(
                                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                            .fill(palette.canvas)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                                    .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                                            )
                                    )
                                }

                                KMTextField(
                                    placeholder: "▲",
                                    text: Binding<String>(
                                        get: { cellLabel },
                                        set: { newText in
                                            var next = stage
                                            if idx < next.labels.count {
                                                next.labels[idx] = newText
                                            }
                                            onChange(next)
                                        }
                                    ),
                                    palette: palette,
                                    mono: true
                                )
                            }
                        }
                        .padding(KM.Space.xs)
                        .frame(width: fixedCellWidth)
                        .frame(maxWidth: fixedCellWidth == nil ? .infinity : nil)
                        .background(
                            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                .fill(palette.surface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                        .strokeBorder(
                                            isDup ? palette.warning : palette.line,
                                            lineWidth: isDup ? KM.Stroke.regular : KM.Stroke.hairline
                                        )
                                )
                        )
                    }
                }
            }
        }
    }

    private func findDuplicateKeys(in keys: [KeyID]) -> Set<KeyID> {
        var seen = Set<KeyID>()
        var dups = Set<KeyID>()
        for key in keys {
            if !seen.insert(key).inserted {
                dups.insert(key)
            }
        }
        return dups
    }

    // MARK: - 3. Preview Groups

    private var previewGroupsCard: some View {
        let groups = grid.previewGroups
        let sum = groups.reduce(0, +)
        let levelCount = grid.levels.count
        let badgeText: String? = groups.isEmpty
            ? nil
            : (sum == levelCount
                ? L10n.tr("gridEditor.previewGroups.sumOk", sum, levelCount)
                : L10n.tr("gridEditor.previewGroups.sumMismatch", sum, levelCount))

        return KMSectionCard(
            title: L10n.tr("gridEditor.previewGroups.title"),
            badge: badgeText,
            subtitle: L10n.tr("gridEditor.previewGroups.subtitle"),
            palette: palette,
            headerAccessory: {
                HStack(spacing: KM.Space.xs) {
                    Button(L10n.tr("gridEditor.previewGroups.autoBalance")) {
                        viewModel.mutate { profile in
                            profile.gridPointer.previewGroups = GridPointerConfig.balancedPreviewGroups(
                                for: profile.gridPointer.levels.count
                            )
                        }
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button(L10n.tr("gridEditor.previewGroups.clear")) {
                        viewModel.mutate { $0.gridPointer.previewGroups = [] }
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .disabled(groups.isEmpty)

                    Button(L10n.tr("gridEditor.previewGroups.addGroup")) {
                        viewModel.mutate { profile in
                            let remaining = max(1, profile.gridPointer.levels.count - profile.gridPointer.previewGroups.reduce(0, +))
                            profile.gridPointer.previewGroups.append(min(3, remaining))
                        }
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                }
            }
        ) {
            if groups.isEmpty {
                Text(L10n.tr("gridEditor.previewGroups.emptyNote"))
                    .font(KM.TypeScale.caption(.regular))
                    .foregroundStyle(palette.inkMuted)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: KM.Space.sm) {
                        ForEach(Array(groups.enumerated()), id: \.offset) { idx, count in
                            HStack(spacing: KM.Space.xs) {
                                Text(L10n.tr("gridEditor.previewGroups.groupChip", idx + 1))
                                    .font(KM.TypeScale.caption(.medium))
                                    .foregroundStyle(palette.inkSecondary)

                                KMStepperPill(
                                    value: Binding<Int>(
                                        get: { count },
                                        set: { next in
                                            viewModel.mutate(coalesceKey: "gp.group.\(idx)") { profile in
                                                guard idx < profile.gridPointer.previewGroups.count else { return }
                                                profile.gridPointer.previewGroups[idx] = next
                                            }
                                        }
                                    ),
                                    range: 1...6,
                                    step: 1,
                                    unit: "",
                                    palette: palette
                                )

                                Button {
                                    viewModel.mutate { profile in
                                        guard idx < profile.gridPointer.previewGroups.count else { return }
                                        profile.gridPointer.previewGroups.remove(at: idx)
                                    }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(KM.TypeScale.micro(.semibold))
                                        .foregroundStyle(palette.inkMuted)
                                        .frame(width: 18, height: 18)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, KM.Space.sm)
                            .padding(.vertical, KM.Space.xs)
                            .background(
                                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                    .fill(palette.canvas)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                            .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                                    )
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Click Action Cycle

    private var actionCycleCard: some View {
        let active = grid.actionCycle
        let inactive = GridClickAction.allCases.filter { !active.contains($0) }

        return KMSectionCard(
            title: L10n.tr("gridEditor.actions.title"),
            subtitle: L10n.tr("gridEditor.actions.subtitle"),
            palette: palette
        ) {
            VStack(alignment: .leading, spacing: KM.Space.sm) {
                VStack(spacing: KM.Space.xs) {
                    ForEach(Array(active.enumerated()), id: \.element) { idx, act in
                        HStack(spacing: KM.Space.sm) {
                            Text("\(idx + 1)")
                                .font(KM.TypeScale.micro(.semibold, mono: true))
                                .foregroundStyle(palette.inkMuted)
                                .frame(width: 18, alignment: .leading)

                            Text(act.displayLabel())
                                .font(KM.TypeScale.label(.medium))
                                .foregroundStyle(palette.inkPrimary)

                            if idx == 0 {
                                Text(L10n.tr("gridEditor.actions.defaultBadge"))
                                    .font(KM.TypeScale.micro(.medium))
                                    .foregroundStyle(palette.activeInk)
                                    .padding(.horizontal, KM.Space.xs)
                                    .padding(.vertical, KM.Space.xxxs)
                                    .background(
                                        RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                            .fill(palette.activeFill)
                                    )
                            }

                            Spacer()

                            Button {
                                guard idx > 0 else { return }
                                viewModel.mutate { $0.gridPointer.actionCycle.swapAt(idx, idx - 1) }
                            } label: {
                                Image(systemName: "arrow.up")
                                    .font(KM.TypeScale.micro(.medium))
                            }
                            .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                            .disabled(idx == 0)

                            Button {
                                guard idx + 1 < active.count else { return }
                                viewModel.mutate { $0.gridPointer.actionCycle.swapAt(idx, idx + 1) }
                            } label: {
                                Image(systemName: "arrow.down")
                                    .font(KM.TypeScale.micro(.medium))
                            }
                            .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                            .disabled(idx + 1 >= active.count)

                            Button {
                                guard active.count > 1 else { return }
                                viewModel.mutate { $0.gridPointer.actionCycle.removeAll { $0 == act } }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(KM.TypeScale.micro(.semibold))
                            }
                            .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                            .disabled(active.count <= 1)
                        }
                        .padding(.horizontal, KM.Space.sm)
                        .padding(.vertical, KM.Space.xs)
                        .background(
                            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                .fill(palette.canvas)
                                .overlay(
                                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                        .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                                )
                        )
                    }
                }

                if !inactive.isEmpty {
                    HStack(spacing: KM.Space.xs) {
                        ForEach(inactive, id: \.self) { act in
                            Button("+ \(act.displayLabel())") {
                                viewModel.mutate { $0.gridPointer.actionCycle.append(act) }
                            }
                            .buttonStyle(KMMonochromeButtonStyle(palette: palette, muted: true, compact: true))
                        }
                    }
                }
            }
        }
    }

    // MARK: - 5. Display & Control Keys

    private var displayAndKeysCard: some View {
        KMSectionCard(
            title: L10n.tr("gridEditor.params.title"),
            subtitle: L10n.tr("gridEditor.params.subtitle"),
            palette: palette
        ) {
            VStack(alignment: .leading, spacing: KM.Space.md) {
                HStack(spacing: KM.Space.xl) {
                    KMCheckboxRow(
                        title: L10n.tr("gridEditor.params.showGrid"),
                        isOn: Binding<Bool>(
                            get: { grid.showGrid },
                            set: { val in viewModel.mutate { $0.gridPointer.showGrid = val } }
                        ),
                        palette: palette,
                        font: KM.TypeScale.label(.regular)
                    )

                    KMCheckboxRow(
                        title: L10n.tr("gridEditor.params.showDiagonals"),
                        isOn: Binding<Bool>(
                            get: { grid.showDiagonals },
                            set: { val in viewModel.mutate { $0.gridPointer.showDiagonals = val } }
                        ),
                        palette: palette,
                        font: KM.TypeScale.label(.regular)
                    )

                    Spacer()

                    HStack(spacing: KM.Space.sm) {
                        Text(L10n.tr("gridEditor.params.holdCancelMs"))
                            .font(KM.TypeScale.caption(.medium))
                            .foregroundStyle(palette.inkSecondary)
                        KMStepperPill(
                            value: Binding<Int>(
                                get: { grid.directClickHoldCancelMs },
                                set: { val in
                                    viewModel.mutate(coalesceKey: "gp.holdCancelMs") {
                                        $0.gridPointer.directClickHoldCancelMs = val
                                    }
                                }
                            ),
                            range: 80...1000,
                            step: 20,
                            unit: "ms",
                            palette: palette
                        )
                    }
                }

                Rectangle()
                    .fill(palette.line)
                    .frame(height: KM.Stroke.hairline)

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: KM.Space.lg),
                        GridItem(.flexible(), spacing: KM.Space.lg),
                    ],
                    spacing: KM.Space.sm
                ) {
                    KMFormRow(label: L10n.tr("gridEditor.params.directClickKey"), palette: palette, labelWidth: 120) {
                        RC003KeyPicker(
                            selection: Binding<KeyID>(
                                get: { grid.directClickKey },
                                set: { k in viewModel.mutate { $0.gridPointer.directClickKey = k } }
                            ),
                            palette: palette
                        )
                    }

                    KMFormRow(label: L10n.tr("gridEditor.params.undoKey"), palette: palette, labelWidth: 120) {
                        RC003KeyPicker(
                            selection: Binding<KeyID>(
                                get: { grid.undoKey },
                                set: { k in viewModel.mutate { $0.gridPointer.undoKey = k } }
                            ),
                            palette: palette
                        )
                    }

                    KMFormRow(label: L10n.tr("gridEditor.params.cancelKey"), palette: palette, labelWidth: 120) {
                        RC003OptionalKeyPicker(
                            selection: Binding<KeyID?>(
                                get: { grid.cancelKey },
                                set: { k in viewModel.mutate { $0.gridPointer.cancelKey = k } }
                            ),
                            palette: palette
                        )
                    }

                    KMFormRow(label: L10n.tr("gridEditor.params.switchActionKey"), palette: palette, labelWidth: 120) {
                        RC003KeyPicker(
                            selection: Binding<KeyID>(
                                get: { grid.switchActionKey },
                                set: { k in viewModel.mutate { $0.gridPointer.switchActionKey = k } }
                            ),
                            palette: palette
                        )
                    }

                    KMFormRow(label: L10n.tr("gridEditor.params.prevActionAltKey"), palette: palette, labelWidth: 120) {
                        RC003OptionalKeyPicker(
                            selection: Binding<KeyID?>(
                                get: { grid.prevActionAltKey },
                                set: { k in viewModel.mutate { $0.gridPointer.prevActionAltKey = k } }
                            ),
                            palette: palette
                        )
                    }

                    KMFormRow(label: L10n.tr("gridEditor.params.nextActionAltKey"), palette: palette, labelWidth: 120) {
                        RC003OptionalKeyPicker(
                            selection: Binding<KeyID?>(
                                get: { grid.nextActionAltKey },
                                set: { k in viewModel.mutate { $0.gridPointer.nextActionAltKey = k } }
                            ),
                            palette: palette
                        )
                    }

                    KMFormRow(label: L10n.tr("gridEditor.params.nextMonitorKey"), palette: palette, labelWidth: 120) {
                        RC003KeyPicker(
                            selection: Binding<KeyID>(
                                get: { grid.nextMonitorKey },
                                set: { k in viewModel.mutate { $0.gridPointer.nextMonitorKey = k } }
                            ),
                            palette: palette
                        )
                    }
                }
            }
        }
    }

    private func formatLargeCount(_ value: Int64) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
