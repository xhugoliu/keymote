import KeymoteCore
import KeymoteMac
import SwiftUI

/// Visual page & cell matrix editor + dock/timing/key parameters editor
/// for the built-in D-Pad Virtual Keyboard tool (`ToolID.virtualKeyboard`).
struct VirtualKeyboardToolEditorView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let palette: KM.PopoverPalette

    private var vk: VirtualKeyboardConfig {
        viewModel.draft.virtualKeyboard
    }

    var body: some View {
        VStack(spacing: 0) {
            vkSubToolbar
            Rectangle()
                .fill(palette.line)
                .frame(height: KM.Stroke.hairline)

            switch viewModel.vkEditorMode {
            case .matrix:
                matrixWorkspace
            case .params:
                paramsWorkspace
            }
        }
        .sheet(isPresented: $viewModel.showVKNewPageSheet) {
            newPageSheet
        }
        .alert(L10n.tr("vkEditor.page.deleteAlertTitle"), isPresented: Binding<Bool>(
            get: { viewModel.pendingDeleteVKPageID != nil },
            set: { if !$0 { viewModel.pendingDeleteVKPageID = nil } }
        )) {
            Button(L10n.tr("layersTab.cancel"), role: .cancel) {
                viewModel.pendingDeleteVKPageID = nil
            }
            Button(L10n.tr("vkEditor.page.delete"), role: .destructive) {
                if let pageID = viewModel.pendingDeleteVKPageID {
                    deletePage(id: pageID)
                }
                viewModel.pendingDeleteVKPageID = nil
            }
        } message: {
            if let pageID = viewModel.pendingDeleteVKPageID,
               let page = vk.pages.first(where: { $0.id == pageID }) {
                Text(L10n.tr("vkEditor.page.deleteConfirm", page.displayName, page.id))
            }
        }
    }

    // MARK: - Sub-Toolbar (Mode Switcher + Page Strip)

    private var vkSubToolbar: some View {
        HStack(spacing: KM.Space.md) {
            KMSegmentedControl(
                options: VKEditorMode.allCases,
                selection: $viewModel.vkEditorMode,
                palette: palette,
                title: \.title
            )
            .frame(width: 212)

            if viewModel.vkEditorMode == .matrix {
                Rectangle()
                    .fill(palette.line)
                    .frame(width: KM.Stroke.hairline, height: 18)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: KM.Space.xxs) {
                        ForEach(vk.pages, id: \.id) { page in
                            pageTabChip(page)
                        }
                    }
                    .padding(KM.Layout.tabBarInset)
                    .background(
                        RoundedRectangle(cornerRadius: KM.Layout.tabBarOuterRadius, style: .continuous)
                            .fill(palette.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: KM.Layout.tabBarOuterRadius, style: .continuous)
                                    .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                            )
                    )
                }

                Spacer(minLength: KM.Space.xs)

                if let currentPage = viewModel.currentVKPage {
                    Button(L10n.tr("vkEditor.page.settings")) {
                        viewModel.showVKPageSettingsPopover.toggle()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .fixedSize()
                    .popover(isPresented: $viewModel.showVKPageSettingsPopover, arrowEdge: .bottom) {
                        pageSettingsPopover(currentPage)
                    }
                }

                Button(L10n.tr("vkEditor.page.new")) {
                    viewModel.newVKPageName = ""
                    viewModel.newVKPageRows = 5
                    viewModel.newVKPageCols = 10
                    viewModel.newVKPageTemplate = .withModifiers
                    viewModel.showVKNewPageSheet = true
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .fixedSize()
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, KM.Space.xl)
        .padding(.vertical, KM.Space.sm)
        .background(palette.canvas)
    }

    private func pageTabChip(_ page: VirtualKeyboardPageSpec) -> some View {
        let selected = (viewModel.selectedVKPageID == page.id)

        return Button {
            selectPage(page)
        } label: {
            HStack(spacing: KM.Space.xxs) {
                Text(page.displayName)
                    .font(KM.TypeScale.label(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? palette.activeInk : palette.inkPrimary)
                    .lineLimit(1)

                Text("\(page.cols)×\(page.rows)")
                    .font(KM.TypeScale.micro(.medium, mono: true))
                    .foregroundStyle(selected ? palette.activeInk.opacity(0.72) : palette.inkMuted)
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
        .contextMenu {
            Button(L10n.tr("vkEditor.page.settings")) {
                selectPage(page)
                viewModel.showVKPageSettingsPopover = true
            }
            Button(L10n.tr("vkEditor.page.duplicate")) {
                duplicatePage(page)
            }
            if let builtin = VirtualKeyboardConfig.builtinPage(id: page.id), builtin != page {
                Button(L10n.tr("vkEditor.page.restoreBuiltin")) {
                    restoreBuiltinPage(id: page.id)
                }
            }
            if vk.pages.count > 1 {
                Divider()
                Button(L10n.tr("vkEditor.page.delete"), role: .destructive) {
                    viewModel.pendingDeleteVKPageID = page.id
                }
            }
        }
    }

    private func selectPage(_ page: VirtualKeyboardPageSpec) {
        viewModel.selectedVKPageID = page.id
        viewModel.selectedVKRow = max(0, min(viewModel.selectedVKRow, max(0, page.rows - 1)))
        viewModel.selectedVKCol = max(0, min(viewModel.selectedVKCol, max(0, page.cols - 1)))
    }

    // MARK: - Matrix Workspace (Interactive Grid + Cell Inspector)

    private var matrixWorkspace: some View {
        KMScrollView(palette: palette) {
            VStack(alignment: .leading, spacing: KM.Space.lg) {
                if let pageIndex = viewModel.currentVKPageIndex, pageIndex < vk.pages.count {
                    let page = vk.pages[pageIndex]
                    matrixCanvasCard(page: page, pageIndex: pageIndex)
                    cellInspectorCard(page: page, pageIndex: pageIndex)
                }
            }
            .padding(.horizontal, KM.Space.xl)
            .padding(.vertical, KM.Space.lg)
        }
    }

    private func matrixCanvasCard(page: VirtualKeyboardPageSpec, pageIndex: Int) -> some View {
        let hasBottomModRow = page.rows > 1 && rowLooksLikeModifierBar(page: page, row: page.rows - 1)
        let needsHScroll = page.cols > 10

        return KMSectionCard(
            title: page.displayName,
            badge: "\(page.id) · \(page.cols)×\(page.rows)",
            palette: palette,
            headerAccessory: {
                HStack(spacing: KM.Space.xs) {
                    // Shift preview toggle
                    KMSegmentedControl(
                        options: [false, true],
                        selection: $viewModel.vkPreviewShift,
                        palette: palette
                    ) { isShift in
                        isShift ? L10n.tr("vkEditor.matrix.previewShift") : L10n.tr("vkEditor.matrix.previewNormal")
                    }
                    .frame(width: 112)

                    // Chinese/English IME preview toggle
                    KMSegmentedControl(
                        options: [false, true],
                        selection: $viewModel.vkPreviewChinese,
                        palette: palette
                    ) { isZH in
                        isZH ? L10n.tr("vkEditor.matrix.previewZH") : L10n.tr("vkEditor.matrix.previewEN")
                    }
                    .frame(width: 98)
                }
            }
        ) {
            Group {
                if needsHScroll {
                    ScrollView(.horizontal, showsIndicators: true) {
                        matrixGridBody(page: page, pageIndex: pageIndex, hasBottomModRow: hasBottomModRow, fixedCellWidth: 58)
                    }
                } else {
                    matrixGridBody(page: page, pageIndex: pageIndex, hasBottomModRow: hasBottomModRow, fixedCellWidth: nil)
                }
            }
        }
    }

    private func matrixGridBody(
        page: VirtualKeyboardPageSpec,
        pageIndex: Int,
        hasBottomModRow: Bool,
        fixedCellWidth: CGFloat?
    ) -> some View {
        let isFirstPage = (pageIndex == 0)

        return VStack(spacing: KM.Space.xs) {
            ForEach(0..<page.rows, id: \.self) { row in
                if hasBottomModRow && row == page.rows - 1 {
                    Rectangle()
                        .fill(palette.lineStrong.opacity(0.65))
                        .frame(height: KM.Stroke.hairline)
                        .padding(.vertical, KM.Space.xxxs)
                }

                HStack(spacing: KM.Space.xs) {
                    ForEach(0..<page.cols, id: \.self) { col in
                        let cell = page.cell(row: row, col: col) ?? .empty
                        let isSelected = (viewModel.selectedVKRow == row && viewModel.selectedVKCol == col)
                        let isStartCursor = isFirstPage && vk.initialRow == row && vk.initialCol == col

                        matrixCellTile(
                            cell: cell,
                            row: row,
                            col: col,
                            page: page,
                            pageIndex: pageIndex,
                            isSelected: isSelected,
                            isStartCursor: isStartCursor,
                            fixedWidth: fixedCellWidth
                        )
                    }
                }
            }
        }
    }

    private func matrixCellTile(
        cell: VirtualKeyboardCell,
        row: Int,
        col: Int,
        page: VirtualKeyboardPageSpec,
        pageIndex: Int,
        isSelected: Bool,
        isStartCursor: Bool,
        fixedWidth: CGFloat?
    ) -> some View {
        let primaryText = cell.displayLabel(shiftActive: viewModel.vkPreviewShift, chineseMode: viewModel.vkPreviewChinese)
        let secondaryHint = cell.secondaryHintLabel(shiftActive: viewModel.vkPreviewShift, chineseMode: viewModel.vkPreviewChinese)
        let isControl: Bool = {
            if case .control(let c) = cell.kind, c != .empty { return true }
            return false
        }()
        let builtinDefaultCell = VirtualKeyboardConfig.builtinPage(id: page.id)?.cell(row: row, col: col)

        return Button {
            viewModel.selectedVKRow = row
            viewModel.selectedVKCol = col
        } label: {
            ZStack {
                if cell.isEmpty {
                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                        .fill(isSelected ? palette.activeFill : palette.canvas.opacity(0.55))
                        .overlay(
                            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                .strokeBorder(
                                    isSelected ? palette.activeFill : palette.line,
                                    style: StrokeStyle(lineWidth: KM.Stroke.hairline, dash: isSelected ? [] : [3, 2])
                                )
                        )
                } else {
                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                        .fill(isSelected ? palette.activeFill : (isControl ? palette.canvas : palette.surfaceRaised))
                        .overlay(
                            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                .strokeBorder(
                                    isSelected ? palette.activeFill : (isControl ? palette.lineStrong.opacity(0.75) : palette.line),
                                    lineWidth: isSelected ? KM.Stroke.regular : KM.Stroke.hairline
                                )
                        )
                }

                if cell.isEmpty {
                    Text("·")
                        .font(KM.TypeScale.caption(.medium, mono: true))
                        .foregroundStyle(isSelected ? palette.activeInk.opacity(0.7) : palette.inkMuted.opacity(0.55))
                } else {
                    Text(primaryText.isEmpty ? " " : primaryText)
                        .font(primaryText.count <= 2 ? KM.TypeScale.body(.medium, mono: true) : KM.TypeScale.caption(.medium))
                        .foregroundStyle(isSelected ? palette.activeInk : (isControl ? palette.inkSecondary : palette.inkPrimary))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, KM.Space.xxs)
                }

                if let secondaryHint, !cell.isEmpty {
                    VStack {
                        HStack {
                            Spacer(minLength: 0)
                            Text(secondaryHint)
                                .font(KM.TypeScale.micro(.regular, mono: true))
                                .foregroundStyle(isSelected ? palette.activeInk.opacity(0.65) : palette.inkMuted)
                                .lineLimit(1)
                                .padding(.top, 2)
                                .padding(.trailing, 4)
                        }
                        Spacer(minLength: 0)
                    }
                }

                if isStartCursor {
                    VStack {
                        HStack {
                            Circle()
                                .fill(isSelected ? palette.activeInk : palette.inkPrimary)
                                .frame(width: 5, height: 5)
                                .padding(.top, 4)
                                .padding(.leading, 4)
                            Spacer(minLength: 0)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(width: fixedWidth, height: 40)
            .frame(maxWidth: fixedWidth == nil ? .infinity : nil)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(L10n.tr("vkEditor.matrix.ctxCopy")) {
                viewModel.vkCopiedCell = cell
            }
            if let copied = viewModel.vkCopiedCell {
                Button(L10n.tr("vkEditor.matrix.ctxPaste")) {
                    updateCell(pageIndex: pageIndex, row: row, col: col, to: copied)
                }
            }
            if !cell.isEmpty {
                Button(L10n.tr("vkEditor.matrix.ctxClear")) {
                    updateCell(pageIndex: pageIndex, row: row, col: col, to: .empty)
                }
            }
            if pageIndex == 0 {
                Button(L10n.tr("vkEditor.matrix.ctxSetInitial")) {
                    viewModel.mutate { profile in
                        profile.virtualKeyboard.initialRow = row
                        profile.virtualKeyboard.initialCol = col
                    }
                }
            }
            if let builtinDefaultCell, builtinDefaultCell != cell {
                Divider()
                Button(L10n.tr("vkEditor.matrix.ctxRestoreDefault")) {
                    updateCell(pageIndex: pageIndex, row: row, col: col, to: builtinDefaultCell)
                }
            }
        }
    }

    private func rowLooksLikeModifierBar(page: VirtualKeyboardPageSpec, row: Int) -> Bool {
        var modCount = 0
        for col in 0..<page.cols {
            guard let cell = page.cell(row: row, col: col) else { continue }
            if case .control(.modifier) = cell.kind {
                modCount += 1
            } else if case .control(.clearModifiers) = cell.kind {
                modCount += 1
            }
        }
        return modCount >= 2
    }

    // MARK: - Cell Inspector

    private enum CellKindMode: String, CaseIterable, Hashable {
        case action
        case control
        case empty

        var title: String {
            switch self {
            case .action: return L10n.tr("vkEditor.cell.kindAction")
            case .control: return L10n.tr("vkEditor.cell.kindControl")
            case .empty: return L10n.tr("vkEditor.cell.kindEmpty")
            }
        }
    }

    private enum ControlTypeOption: String, CaseIterable, Hashable {
        case modifier
        case clearModifiers
        case cycleDockPosition
        case switchMonitor
        case dismiss

        var title: String {
            switch self {
            case .modifier: return L10n.tr("vkEditor.cell.controlModifier")
            case .clearModifiers: return L10n.tr("vkEditor.cell.controlClearMods")
            case .cycleDockPosition: return L10n.tr("vkEditor.cell.controlCycleDock")
            case .switchMonitor: return L10n.tr("vkEditor.cell.controlSwitchMonitor")
            case .dismiss: return L10n.tr("vkEditor.cell.controlDismiss")
            }
        }
    }

    @ViewBuilder
    private func cellInspectorCard(page: VirtualKeyboardPageSpec, pageIndex: Int) -> some View {
        let row = max(0, min(viewModel.selectedVKRow, max(0, page.rows - 1)))
        let col = max(0, min(viewModel.selectedVKCol, max(0, page.cols - 1)))
        let cell = page.cell(row: row, col: col) ?? .empty
        let isFirstPage = (pageIndex == 0)
        let isStartCursor = isFirstPage && vk.initialRow == row && vk.initialCol == col
        let builtinDefaultCell = VirtualKeyboardConfig.builtinPage(id: page.id)?.cell(row: row, col: col)
        let canRestoreCell = builtinDefaultCell != nil && builtinDefaultCell != cell

        let currentKindMode: CellKindMode = {
            switch cell.kind {
            case .action: return .action
            case .control(.empty): return .empty
            case .control: return .control
            }
        }()

        KMSectionCard(
            title: L10n.tr("vkEditor.cell.title"),
            badge: L10n.tr("vkEditor.cell.coordBadge", row, col),
            palette: palette,
            headerAccessory: {
                HStack(spacing: KM.Space.xs) {
                    if isFirstPage {
                        Button(isStartCursor ? L10n.tr("vkEditor.cell.isInitial") : L10n.tr("vkEditor.cell.setInitial")) {
                            viewModel.mutate { profile in
                                profile.virtualKeyboard.initialRow = row
                                profile.virtualKeyboard.initialCol = col
                            }
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, prominent: isStartCursor, compact: true))
                        .disabled(isStartCursor)
                    }

                    Button(L10n.tr("vkEditor.cell.copy")) {
                        viewModel.vkCopiedCell = cell
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    if let copied = viewModel.vkCopiedCell {
                        Button(L10n.tr("vkEditor.cell.paste")) {
                            updateCell(pageIndex: pageIndex, row: row, col: col, to: copied)
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    }

                    if canRestoreCell, let builtinDefaultCell {
                        Button(L10n.tr("vkEditor.cell.restoreDefault")) {
                            updateCell(pageIndex: pageIndex, row: row, col: col, to: builtinDefaultCell)
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    }

                    if !cell.isEmpty {
                        Button(L10n.tr("vkEditor.cell.clearEmpty")) {
                            updateCell(pageIndex: pageIndex, row: row, col: col, to: .empty)
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, muted: true, compact: true))
                    }
                }
            }
        ) {
            VStack(alignment: .leading, spacing: KM.Space.md) {
                KMSegmentedControl(
                    options: CellKindMode.allCases,
                    selection: Binding<CellKindMode>(
                        get: { currentKindMode },
                        set: { nextMode in
                            guard nextMode != currentKindMode else { return }
                            switch nextMode {
                            case .action:
                                let defaultAct: Action = .input(.keyChord(KeyChord(key: .space)))
                                updateCell(
                                    pageIndex: pageIndex,
                                    row: row,
                                    col: col,
                                    to: VirtualKeyboardCell(label: "Space", kind: .action(defaultAct, absorbsModifiers: true))
                                )
                            case .control:
                                updateCell(
                                    pageIndex: pageIndex,
                                    row: row,
                                    col: col,
                                    to: .modifier(.leftCommand)
                                )
                            case .empty:
                                updateCell(pageIndex: pageIndex, row: row, col: col, to: .empty)
                            }
                        }
                    ),
                    palette: palette,
                    title: \.title
                )
                .frame(maxWidth: 340)

                switch cell.kind {
                case .control(.empty):
                    Text(L10n.tr("vkEditor.cell.emptyDesc"))
                        .font(KM.TypeScale.caption(.regular))
                        .foregroundStyle(palette.inkSecondary)

                case .action(let currentAction, let absorbsModifiers):
                    actionCellEditor(
                        cell: cell,
                        action: currentAction,
                        absorbsModifiers: absorbsModifiers,
                        pageIndex: pageIndex,
                        row: row,
                        col: col
                    )

                case .control(let currentControl):
                    controlCellEditor(
                        cell: cell,
                        control: currentControl,
                        pageIndex: pageIndex,
                        row: row,
                        col: col
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func actionCellEditor(
        cell: VirtualKeyboardCell,
        action: Action,
        absorbsModifiers: Bool,
        pageIndex: Int,
        row: Int,
        col: Int
    ) -> some View {
        let availableLayers = viewModel.draft.keymap.allOrderedLayerIDs.compactMap { viewModel.draft.keymap.layers[$0] }
        let isKeyChord: Bool = {
            if case .input(.keyChord) = action { return true }
            return false
        }()

        VStack(alignment: .leading, spacing: KM.Space.md) {
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: KM.Space.lg),
                    GridItem(.flexible(), spacing: KM.Space.lg),
                ],
                spacing: KM.Space.xs
            ) {
                KMFormRow(label: L10n.tr("vkEditor.cell.labelPrimary"), palette: palette, labelWidth: 78) {
                    KMTextField(
                        placeholder: action.defaultHUDLabel,
                        text: Binding<String>(
                            get: { VirtualKeyboardLocalization.displayBuiltinCellLabel(cell.label, kind: cell.kind) },
                            set: { input in
                                let stored = VirtualKeyboardLocalization.canonicalCellLabelIfMatchingDefault(input, kind: cell.kind)
                                let updated = VirtualKeyboardCell(
                                    label: stored,
                                    shiftedLabel: cell.shiftedLabel,
                                    chineseLabel: cell.chineseLabel,
                                    chineseShiftedLabel: cell.chineseShiftedLabel,
                                    kind: cell.kind
                                )
                                updateCell(pageIndex: pageIndex, row: row, col: col, to: updated, coalesceKey: "vk.cell.lbl.\(pageIndex).\(row).\(col)")
                            }
                        ),
                        palette: palette
                    )
                }

                KMFormRow(label: L10n.tr("vkEditor.cell.labelShifted"), palette: palette, labelWidth: 78) {
                    KMTextField(
                        placeholder: L10n.tr("vkEditor.cell.optionalPlaceholder"),
                        text: Binding<String>(
                            get: { cell.shiftedLabel ?? "" },
                            set: { input in
                                let updated = VirtualKeyboardCell(
                                    label: cell.label,
                                    shiftedLabel: input.isEmpty ? nil : input,
                                    chineseLabel: cell.chineseLabel,
                                    chineseShiftedLabel: cell.chineseShiftedLabel,
                                    kind: cell.kind
                                )
                                updateCell(pageIndex: pageIndex, row: row, col: col, to: updated, coalesceKey: "vk.cell.sh.\(pageIndex).\(row).\(col)")
                            }
                        ),
                        palette: palette
                    )
                }

                KMFormRow(label: L10n.tr("vkEditor.cell.labelChinese"), palette: palette, labelWidth: 78) {
                    KMTextField(
                        placeholder: L10n.tr("vkEditor.cell.optionalPlaceholder"),
                        text: Binding<String>(
                            get: { cell.chineseLabel ?? "" },
                            set: { input in
                                let updated = VirtualKeyboardCell(
                                    label: cell.label,
                                    shiftedLabel: cell.shiftedLabel,
                                    chineseLabel: input.isEmpty ? nil : input,
                                    chineseShiftedLabel: cell.chineseShiftedLabel,
                                    kind: cell.kind
                                )
                                updateCell(pageIndex: pageIndex, row: row, col: col, to: updated, coalesceKey: "vk.cell.zh.\(pageIndex).\(row).\(col)")
                            }
                        ),
                        palette: palette
                    )
                }

                KMFormRow(label: L10n.tr("vkEditor.cell.labelChineseShifted"), palette: palette, labelWidth: 78) {
                    KMTextField(
                        placeholder: L10n.tr("vkEditor.cell.optionalPlaceholder"),
                        text: Binding<String>(
                            get: { cell.chineseShiftedLabel ?? "" },
                            set: { input in
                                let updated = VirtualKeyboardCell(
                                    label: cell.label,
                                    shiftedLabel: cell.shiftedLabel,
                                    chineseLabel: cell.chineseLabel,
                                    chineseShiftedLabel: input.isEmpty ? nil : input,
                                    kind: cell.kind
                                )
                                updateCell(pageIndex: pageIndex, row: row, col: col, to: updated, coalesceKey: "vk.cell.zhsh.\(pageIndex).\(row).\(col)")
                            }
                        ),
                        palette: palette
                    )
                }
            }

            if isKeyChord {
                KMCheckboxRow(
                    title: L10n.tr("vkEditor.cell.absorbsModifiers"),
                    isOn: Binding<Bool>(
                        get: { absorbsModifiers },
                        set: { nextAbsorb in
                            let updated = VirtualKeyboardCell(
                                label: cell.label,
                                shiftedLabel: cell.shiftedLabel,
                                chineseLabel: cell.chineseLabel,
                                chineseShiftedLabel: cell.chineseShiftedLabel,
                                kind: .action(action, absorbsModifiers: nextAbsorb)
                            )
                            updateCell(pageIndex: pageIndex, row: row, col: col, to: updated)
                        }
                    ),
                    palette: palette
                )
            }

            Rectangle()
                .fill(palette.line)
                .frame(height: KM.Stroke.hairline)

            ActionEditorView(
                action: Binding<Action>(
                    get: { action },
                    set: { newAction in
                        let newAbsorb: Bool = {
                            if case .input(.keyChord) = newAction { return absorbsModifiers || !isKeyChord }
                            return false
                        }()
                        let updated = VirtualKeyboardCell(
                            label: cell.label.isEmpty ? newAction.defaultHUDLabel : cell.label,
                            shiftedLabel: cell.shiftedLabel,
                            chineseLabel: cell.chineseLabel,
                            chineseShiftedLabel: cell.chineseShiftedLabel,
                            kind: .action(newAction, absorbsModifiers: newAbsorb)
                        )
                        updateCell(pageIndex: pageIndex, row: row, col: col, to: updated)
                    }
                ),
                availableLayers: availableLayers,
                availableAudioInputs: viewModel.snapshot.voice.physicalInputs,
                palette: palette,
                allowEngineAndMacro: true,
                allowExternalCommands: viewModel.snapshot.config.allowExternalCommands,
                onEnableExternalCommands: { viewModel.appViewModel.setAllowExternalCommands(true) },
                onRecordingStateChanged: { viewModel.setShortcutRecordingActive($0) }
            )
        }
    }

    @ViewBuilder
    private func controlCellEditor(
        cell: VirtualKeyboardCell,
        control: VirtualKeyboardControl,
        pageIndex: Int,
        row: Int,
        col: Int
    ) -> some View {
        let currentOption: ControlTypeOption = {
            switch control {
            case .modifier: return .modifier
            case .clearModifiers: return .clearModifiers
            case .cycleDockPosition: return .cycleDockPosition
            case .switchMonitor: return .switchMonitor
            case .dismiss, .empty: return .dismiss
            }
        }()

        VStack(alignment: .leading, spacing: KM.Space.sm) {
            KMFormRow(label: L10n.tr("vkEditor.cell.controlType"), palette: palette, labelWidth: 84) {
                KMMenuPicker(
                    options: ControlTypeOption.allCases,
                    selection: Binding<ControlTypeOption>(
                        get: { currentOption },
                        set: { next in
                            let newCell: VirtualKeyboardCell = switch next {
                            case .modifier: .modifier(.leftCommand)
                            case .clearModifiers: .control("Clr", .clearModifiers)
                            case .cycleDockPosition: .control("Dock", .cycleDockPosition)
                            case .switchMonitor: .control("Disp", .switchMonitor)
                            case .dismiss: .control("Exit", .dismiss)
                            }
                            updateCell(pageIndex: pageIndex, row: row, col: col, to: newCell)
                        }
                    ),
                    palette: palette,
                    title: \.title
                )
            }

            if case .modifier(let currentMod) = control {
                KMFormRow(label: L10n.tr("vkEditor.cell.modifierKey"), palette: palette, labelWidth: 84) {
                    ModifierKeyPicker(
                        selection: Binding<ModifierKey>(
                            get: { currentMod },
                            set: { nextMod in
                                updateCell(pageIndex: pageIndex, row: row, col: col, to: .modifier(nextMod))
                            }
                        ),
                        palette: palette
                    )
                }
            }

            KMFormRow(label: L10n.tr("vkEditor.cell.labelPrimary"), palette: palette, labelWidth: 84) {
                KMTextField(
                    placeholder: L10n.tr("vkEditor.cell.labelPrimary"),
                    text: Binding<String>(
                        get: { VirtualKeyboardLocalization.displayBuiltinCellLabel(cell.label, kind: cell.kind) },
                        set: { input in
                            let stored = VirtualKeyboardLocalization.canonicalCellLabelIfMatchingDefault(input, kind: cell.kind)
                            let updated = VirtualKeyboardCell(
                                label: stored,
                                shiftedLabel: cell.shiftedLabel,
                                chineseLabel: cell.chineseLabel,
                                chineseShiftedLabel: cell.chineseShiftedLabel,
                                kind: cell.kind
                            )
                            updateCell(pageIndex: pageIndex, row: row, col: col, to: updated, coalesceKey: "vk.ctrl.lbl.\(pageIndex).\(row).\(col)")
                        }
                    ),
                    palette: palette
                )
            }
        }
    }

    // MARK: - Page Settings Popover & New Page Sheet

    private func pageSettingsPopover(_ page: VirtualKeyboardPageSpec) -> some View {
        let pageIndex = vk.pages.firstIndex { $0.id == page.id } ?? 0
        let builtin = VirtualKeyboardConfig.builtinPage(id: page.id)

        return VStack(alignment: .leading, spacing: KM.Space.md) {
            HStack {
                Text(L10n.tr("vkEditor.page.title"))
                    .font(KM.TypeScale.body(.semibold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Text(page.id)
                    .font(KM.TypeScale.micro(.regular, mono: true))
                    .foregroundStyle(palette.inkMuted)
            }

            KMFormRow(label: L10n.tr("vkEditor.page.name"), palette: palette, labelWidth: 64) {
                KMTextField(
                    placeholder: L10n.tr("vkEditor.page.namePlaceholder"),
                    text: Binding<String>(
                        get: { page.displayName },
                        set: { input in
                            let canonical = VirtualKeyboardLocalization.canonicalPageNameIfMatchingDefault(id: page.id, displayInput: input)
                            viewModel.mutate(coalesceKey: "vk.page.name.\(page.id)") { profile in
                                guard let idx = profile.virtualKeyboard.pages.firstIndex(where: { $0.id == page.id }) else { return }
                                let p = profile.virtualKeyboard.pages[idx]
                                profile.virtualKeyboard.pages[idx] = VirtualKeyboardPageSpec(
                                    id: p.id,
                                    name: canonical,
                                    rows: p.rows,
                                    cols: p.cols,
                                    cells: p.cells
                                )
                            }
                        }
                    ),
                    palette: palette
                )
            }

            HStack(spacing: KM.Space.md) {
                VStack(alignment: .leading, spacing: KM.Space.xxs) {
                    Text(L10n.tr("vkEditor.page.rows"))
                        .font(KM.TypeScale.caption(.medium))
                        .foregroundStyle(palette.inkSecondary)
                    KMStepperPill(
                        value: Binding<Int>(
                            get: { page.rows },
                            set: { newRows in resizePage(id: page.id, rows: newRows, cols: page.cols) }
                        ),
                        range: 1...8,
                        step: 1,
                        unit: "",
                        palette: palette
                    )
                }

                VStack(alignment: .leading, spacing: KM.Space.xxs) {
                    Text(L10n.tr("vkEditor.page.cols"))
                        .font(KM.TypeScale.caption(.medium))
                        .foregroundStyle(palette.inkSecondary)
                    KMStepperPill(
                        value: Binding<Int>(
                            get: { page.cols },
                            set: { newCols in resizePage(id: page.id, rows: page.rows, cols: newCols) }
                        ),
                        range: 1...16,
                        step: 1,
                        unit: "",
                        palette: palette
                    )
                }
            }

            if page.cols == VirtualKeyboardConfig.sharedModifierRow.count {
                Button(L10n.tr("vkEditor.page.applyModRow")) {
                    viewModel.mutate { profile in
                        guard let idx = profile.virtualKeyboard.pages.firstIndex(where: { $0.id == page.id }) else { return }
                        profile.virtualKeyboard.pages[idx] = profile.virtualKeyboard.pages[idx].applyingSharedModifierRow()
                    }
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
            }

            if vk.pages.count > 1 {
                HStack(spacing: KM.Space.xs) {
                    Text(L10n.tr("vkEditor.page.order"))
                        .font(KM.TypeScale.caption(.medium))
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    Button(L10n.tr("layersTab.popover.moveLeft")) {
                        movePage(at: pageIndex, delta: -1)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .disabled(pageIndex == 0)

                    Button(L10n.tr("layersTab.popover.moveRight")) {
                        movePage(at: pageIndex, delta: 1)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .disabled(pageIndex + 1 >= vk.pages.count)
                }
            }

            Rectangle()
                .fill(palette.line)
                .frame(height: KM.Stroke.hairline)

            HStack(spacing: KM.Space.xs) {
                Button(L10n.tr("vkEditor.page.duplicate")) {
                    viewModel.showVKPageSettingsPopover = false
                    duplicatePage(page)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                if let builtin, builtin != page {
                    Button(L10n.tr("vkEditor.page.restoreBuiltin")) {
                        viewModel.showVKPageSettingsPopover = false
                        restoreBuiltinPage(id: page.id)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                }

                Spacer(minLength: 0)

                if vk.pages.count > 1 {
                    Button(L10n.tr("vkEditor.page.delete")) {
                        viewModel.showVKPageSettingsPopover = false
                        viewModel.pendingDeleteVKPageID = page.id
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                }
            }
        }
        .padding(KM.Space.lg)
        .frame(width: 316)
        .background(palette.canvas)
    }

    private var newPageSheet: some View {
        VStack(alignment: .leading, spacing: KM.Space.md) {
            Text(L10n.tr("vkEditor.page.newSheetTitle"))
                .font(KM.TypeScale.title(.semibold))
                .foregroundStyle(palette.inkPrimary)

            KMFormRow(label: L10n.tr("vkEditor.page.name"), palette: palette, labelWidth: 72) {
                KMTextField(
                    placeholder: L10n.tr("vkEditor.page.newSheetPlaceholder"),
                    text: $viewModel.newVKPageName,
                    palette: palette,
                    onSubmit: { createNewPage() }
                )
            }

            KMFormRow(label: L10n.tr("vkEditor.page.template"), palette: palette, labelWidth: 72) {
                KMMenuPicker(
                    options: VKNewPageTemplate.allCases,
                    selection: $viewModel.newVKPageTemplate,
                    palette: palette,
                    title: \.title
                )
            }

            if viewModel.newVKPageTemplate != .cloneCurrent {
                HStack(spacing: KM.Space.lg) {
                    KMFormRow(label: L10n.tr("vkEditor.page.rows"), palette: palette, labelWidth: 72) {
                        KMStepperPill(
                            value: $viewModel.newVKPageRows,
                            range: (viewModel.newVKPageTemplate == .withModifiers ? 2 : 1)...8,
                            step: 1,
                            unit: "",
                            palette: palette
                        )
                    }

                    if viewModel.newVKPageTemplate == .blank {
                        KMFormRow(label: L10n.tr("vkEditor.page.cols"), palette: palette, labelWidth: 44) {
                            KMStepperPill(
                                value: $viewModel.newVKPageCols,
                                range: 1...16,
                                step: 1,
                                unit: "",
                                palette: palette
                            )
                        }
                    }
                }
            }

            HStack {
                Spacer()
                Button(L10n.tr("layersTab.cancel")) {
                    viewModel.showVKNewPageSheet = false
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette))

                Button(L10n.tr("vkEditor.page.create")) {
                    createNewPage()
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, prominent: true))
            }
        }
        .padding(KM.Space.xl)
        .frame(width: 440)
        .background(palette.canvas)
    }

    // MARK: - Behavior & Physical Keys Workspace

    private var paramsWorkspace: some View {
        KMScrollView(palette: palette) {
            VStack(alignment: .leading, spacing: KM.Space.lg) {
                dockAndCursorCard
                timingCard
                physicalKeysCard
                holdModifiersCard
                ToolFallbackKeysCard(
                    toolID: .virtualKeyboard,
                    viewModel: viewModel,
                    palette: palette
                )
            }
            .padding(.horizontal, KM.Space.xl)
            .padding(.vertical, KM.Space.lg)
        }
    }

    private var dockAndCursorCard: some View {
        let currentDock = vk.initialDockPosition
        let firstPage = vk.pages.first
        let maxRow = max(0, (firstPage?.rows ?? 1) - 1)
        let maxCol = max(0, (firstPage?.cols ?? 1) - 1)

        return KMSectionCard(
            title: L10n.tr("vkEditor.params.dockTitle"),
            subtitle: L10n.tr("vkEditor.params.dockSubtitle"),
            palette: palette
        ) {
            HStack(alignment: .top, spacing: KM.Space.lg) {
                // Visual 4-edge screen diagram matching HUD placement map
                ZStack {
                    RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                        .fill(palette.canvas)
                        .overlay(
                            RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                                .strokeBorder(palette.lineStrong, lineWidth: KM.Stroke.regular)
                        )

                    dockHotspot(.top, alignment: .top, current: currentDock)
                    dockHotspot(.bottom, alignment: .bottom, current: currentDock)
                    dockHotspot(.left, alignment: .leading, current: currentDock)
                    dockHotspot(.right, alignment: .trailing, current: currentDock)
                }
                .frame(width: 224, height: 136)

                VStack(alignment: .leading, spacing: KM.Space.sm) {
                    Text(L10n.tr("vkEditor.params.dockCurrent", currentDock.displayLabel))
                        .font(KM.TypeScale.body(.semibold))
                        .foregroundStyle(palette.inkPrimary)

                    Text(L10n.tr("vkEditor.params.dockMemoryNote"))
                        .font(KM.TypeScale.caption(.regular))
                        .foregroundStyle(palette.inkSecondary)

                    KMSegmentedControl(
                        options: VirtualKeyboardDockPosition.allCases,
                        selection: Binding<VirtualKeyboardDockPosition>(
                            get: { currentDock },
                            set: { pos in viewModel.mutate { $0.virtualKeyboard.initialDockPosition = pos } }
                        ),
                        palette: palette,
                        title: \.displayLabel
                    )
                    .frame(maxWidth: 320)

                    Rectangle()
                        .fill(palette.line)
                        .frame(height: KM.Stroke.hairline)

                    VStack(alignment: .leading, spacing: KM.Space.xs) {
                        Text(L10n.tr("vkEditor.params.initialCursor"))
                            .font(KM.TypeScale.caption(.medium))
                            .foregroundStyle(palette.inkSecondary)

                        HStack(spacing: KM.Space.lg) {
                            HStack(spacing: KM.Space.xs) {
                                Text(L10n.tr("vkEditor.params.initialRow"))
                                    .font(KM.TypeScale.caption(.regular))
                                    .foregroundStyle(palette.inkMuted)
                                KMStepperPill(
                                    value: Binding<Int>(
                                        get: { min(vk.initialRow, maxRow) },
                                        set: { r in
                                            viewModel.mutate(coalesceKey: "vk.initRow") { $0.virtualKeyboard.initialRow = r }
                                        }
                                    ),
                                    range: 0...maxRow,
                                    step: 1,
                                    unit: "",
                                    palette: palette
                                )
                            }

                            HStack(spacing: KM.Space.xs) {
                                Text(L10n.tr("vkEditor.params.initialCol"))
                                    .font(KM.TypeScale.caption(.regular))
                                    .foregroundStyle(palette.inkMuted)
                                KMStepperPill(
                                    value: Binding<Int>(
                                        get: { min(vk.initialCol, maxCol) },
                                        set: { c in
                                            viewModel.mutate(coalesceKey: "vk.initCol") { $0.virtualKeyboard.initialCol = c }
                                        }
                                    ),
                                    range: 0...maxCol,
                                    step: 1,
                                    unit: "",
                                    palette: palette
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    private func dockHotspot(_ pos: VirtualKeyboardDockPosition, alignment: Alignment, current: VirtualKeyboardDockPosition) -> some View {
        let selected = (pos == current)
        return VStack {
            if alignment == .bottom { Spacer(minLength: 0) }
            HStack {
                if alignment == .trailing { Spacer(minLength: 0) }
                Button {
                    viewModel.mutate { $0.virtualKeyboard.initialDockPosition = pos }
                } label: {
                    Text(pos.displayLabel)
                        .font(KM.TypeScale.micro(selected ? .semibold : .medium))
                        .foregroundStyle(selected ? palette.activeInk : palette.inkSecondary)
                        .padding(.horizontal, KM.Space.sm)
                        .padding(.vertical, KM.Space.xxs)
                        .background(
                            RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                .fill(selected ? palette.activeFill : palette.surfaceRaised)
                                .overlay(
                                    RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                        .strokeBorder(selected ? palette.activeFill : palette.line, lineWidth: KM.Stroke.hairline)
                                )
                        )
                }
                .buttonStyle(.plain)
                if alignment == .leading { Spacer(minLength: 0) }
            }
            if alignment == .top { Spacer(minLength: 0) }
        }
        .padding(KM.Space.sm)
    }

    private var timingCard: some View {
        KMSectionCard(
            title: L10n.tr("vkEditor.params.timingTitle"),
            subtitle: L10n.tr("vkEditor.params.timingSubtitle"),
            palette: palette
        ) {
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: KM.Space.lg),
                    GridItem(.flexible(), spacing: KM.Space.lg),
                ],
                spacing: KM.Space.sm
            ) {
                vkMsRow(L10n.tr("vkEditor.params.directionHoldJumpMs"), value: vk.directionHoldJumpMs, range: 80...800, step: 10) { v in
                    viewModel.mutate(coalesceKey: "vk.dirJump") { $0.virtualKeyboard.directionHoldJumpMs = v }
                }
                vkMsRow(L10n.tr("vkEditor.params.okRepeatDelayMs"), value: vk.okRepeatDelayMs, range: 100...800, step: 10) { v in
                    viewModel.mutate(coalesceKey: "vk.okDelay") { $0.virtualKeyboard.okRepeatDelayMs = v }
                }
                vkMsRow(L10n.tr("vkEditor.params.okRepeatIntervalMs"), value: vk.okRepeatIntervalMs, range: 20...300, step: 5) { v in
                    viewModel.mutate(coalesceKey: "vk.okInt") { $0.virtualKeyboard.okRepeatIntervalMs = v }
                }
                vkMsRow(L10n.tr("vkEditor.params.physicalHoldMs"), value: vk.physicalHoldMs, range: 100...800, step: 10) { v in
                    viewModel.mutate(coalesceKey: "vk.physHold") { $0.virtualKeyboard.physicalHoldMs = v }
                }
                vkMsRow(L10n.tr("vkEditor.params.closeHoldDockMs"), value: vk.closeHoldDockMs, range: 100...800, step: 10) { v in
                    viewModel.mutate(coalesceKey: "vk.closeHold") { $0.virtualKeyboard.closeHoldDockMs = v }
                }
            }
        }
    }

    private func vkMsRow(_ title: String, value: Int, range: ClosedRange<Int>, step: Int, onChange: @escaping @MainActor (Int) -> Void) -> some View {
        HStack(spacing: KM.Space.sm) {
            Text(title)
                .font(KM.TypeScale.caption(.medium))
                .foregroundStyle(palette.inkPrimary)
                .lineLimit(1)
            Spacer(minLength: KM.Space.xs)
            KMStepperPill(
                value: Binding<Int>(get: { value }, set: { onChange($0) }),
                range: range,
                step: step,
                unit: "ms",
                palette: palette
            )
        }
    }

    private var physicalKeysCard: some View {
        KMSectionCard(
            title: L10n.tr("vkEditor.params.keysTitle"),
            subtitle: L10n.tr("vkEditor.params.keysSubtitle"),
            palette: palette
        ) {
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: KM.Space.lg),
                    GridItem(.flexible(), spacing: KM.Space.lg),
                ],
                spacing: KM.Space.sm
            ) {
                KMFormRow(label: L10n.tr("vkEditor.params.closeKey"), palette: palette, labelWidth: 120) {
                    RC003KeyPicker(
                        selection: Binding<KeyID>(get: { vk.closeKey }, set: { k in viewModel.mutate { $0.virtualKeyboard.closeKey = k } }),
                        palette: palette
                    )
                }
                KMFormRow(label: L10n.tr("vkEditor.params.confirmKey"), palette: palette, labelWidth: 120) {
                    RC003KeyPicker(
                        selection: Binding<KeyID>(get: { vk.confirmKey }, set: { k in viewModel.mutate { $0.virtualKeyboard.confirmKey = k } }),
                        palette: palette
                    )
                }
                KMFormRow(label: L10n.tr("vkEditor.params.backspaceKey"), palette: palette, labelWidth: 120) {
                    RC003KeyPicker(
                        selection: Binding<KeyID>(get: { vk.backspaceKey }, set: { k in viewModel.mutate { $0.virtualKeyboard.backspaceKey = k } }),
                        palette: palette
                    )
                }
                KMFormRow(label: L10n.tr("vkEditor.params.spaceKey"), palette: palette, labelWidth: 120) {
                    RC003KeyPicker(
                        selection: Binding<KeyID>(get: { vk.spaceKey }, set: { k in viewModel.mutate { $0.virtualKeyboard.spaceKey = k } }),
                        palette: palette
                    )
                }
                KMFormRow(label: L10n.tr("vkEditor.params.returnKey"), palette: palette, labelWidth: 120) {
                    RC003KeyPicker(
                        selection: Binding<KeyID>(get: { vk.returnKey }, set: { k in viewModel.mutate { $0.virtualKeyboard.returnKey = k } }),
                        palette: palette
                    )
                }
                KMFormRow(label: L10n.tr("vkEditor.params.prevPageKey"), palette: palette, labelWidth: 120) {
                    RC003KeyPicker(
                        selection: Binding<KeyID>(get: { vk.prevPageKey }, set: { k in viewModel.mutate { $0.virtualKeyboard.prevPageKey = k } }),
                        palette: palette
                    )
                }
                KMFormRow(label: L10n.tr("vkEditor.params.nextPageKey"), palette: palette, labelWidth: 120) {
                    RC003KeyPicker(
                        selection: Binding<KeyID>(get: { vk.nextPageKey }, set: { k in viewModel.mutate { $0.virtualKeyboard.nextPageKey = k } }),
                        palette: palette
                    )
                }
            }
        }
    }

    private var holdModifiersCard: some View {
        KMSectionCard(
            title: L10n.tr("vkEditor.params.holdModsTitle"),
            subtitle: L10n.tr("vkEditor.params.holdModsSubtitle"),
            palette: palette
        ) {
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: KM.Space.lg),
                    GridItem(.flexible(), spacing: KM.Space.lg),
                ],
                spacing: KM.Space.sm
            ) {
                holdModifierRow(key: vk.backspaceKey, label: L10n.tr("vkEditor.params.backHoldMod")) {
                    ModifierKeyPicker(
                        selection: Binding<ModifierKey>(
                            get: { vk.backHoldModifier },
                            set: { m in viewModel.mutate { $0.virtualKeyboard.backHoldModifier = m } }
                        ),
                        palette: palette
                    )
                }
                holdModifierRow(key: vk.spaceKey, label: L10n.tr("vkEditor.params.homeHoldMod")) {
                    ModifierKeyPicker(
                        selection: Binding<ModifierKey>(
                            get: { vk.homeHoldModifier },
                            set: { m in viewModel.mutate { $0.virtualKeyboard.homeHoldModifier = m } }
                        ),
                        palette: palette
                    )
                }
                holdModifierRow(key: vk.prevPageKey, label: L10n.tr("vkEditor.params.prevPageHoldMod")) {
                    ModifierKeyPicker(
                        selection: Binding<ModifierKey>(
                            get: { vk.prevPageHoldModifier },
                            set: { m in viewModel.mutate { $0.virtualKeyboard.prevPageHoldModifier = m } }
                        ),
                        palette: palette
                    )
                }
                holdModifierRow(key: vk.nextPageKey, label: L10n.tr("vkEditor.params.nextPageHoldMod")) {
                    ModifierKeyPicker(
                        selection: Binding<ModifierKey>(
                            get: { vk.nextPageHoldModifier },
                            set: { m in viewModel.mutate { $0.virtualKeyboard.nextPageHoldModifier = m } }
                        ),
                        palette: palette
                    )
                }
            }
        }
    }

    private func holdModifierRow<Content: View>(
        key: KeyID,
        label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .center, spacing: KM.Space.md) {
            HStack(spacing: KM.Space.xs) {
                RC003KeyIcon(key: key, size: 12)
                    .foregroundStyle(palette.inkPrimary)
                Text(label)
                    .font(KM.TypeScale.caption(.medium))
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(1)
            }
            .frame(width: 132, alignment: .leading)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Mutation Helpers

    private func updateCell(
        pageIndex: Int,
        row: Int,
        col: Int,
        to cell: VirtualKeyboardCell,
        coalesceKey: String? = nil
    ) {
        viewModel.mutate(coalesceKey: coalesceKey) { profile in
            guard pageIndex < profile.virtualKeyboard.pages.count else { return }
            profile.virtualKeyboard.pages[pageIndex] = profile.virtualKeyboard.pages[pageIndex]
                .updatingCell(row: row, col: col, to: cell)
        }
    }

    private func resizePage(id: String, rows: Int, cols: Int) {
        viewModel.mutate { profile in
            guard let idx = profile.virtualKeyboard.pages.firstIndex(where: { $0.id == id }) else { return }
            let original = profile.virtualKeyboard.pages[idx]
            var resized = original.resized(rows: rows, cols: cols)
            // Guard against shrinking away all non-empty cells (keeps validator clean).
            if !resized.cells.contains(where: { !$0.isEmpty }) {
                let fallback = original.cells.first(where: { !$0.isEmpty })
                    ?? VirtualKeyboardCell.ansi("Space", key: .space)
                resized = resized.updatingCell(row: 0, col: 0, to: fallback)
            }
            profile.virtualKeyboard.pages[idx] = resized
            profile.virtualKeyboard.clampInitialCursor()
        }
    }

    private func movePage(at index: Int, delta: Int) {
        let target = index + delta
        guard index >= 0, target >= 0, index < vk.pages.count, target < vk.pages.count else { return }
        viewModel.mutate { profile in
            profile.virtualKeyboard.pages.swapAt(index, target)
            profile.virtualKeyboard.clampInitialCursor()
        }
    }

    private func duplicatePage(_ page: VirtualKeyboardPageSpec) {
        let copyName = L10n.tr("vkEditor.page.copySuffix", page.displayName)
        let newID = vk.nextAvailablePageID(suggestedName: copyName)
        let copy = VirtualKeyboardPageSpec(
            id: newID,
            name: copyName,
            rows: page.rows,
            cols: page.cols,
            cells: page.cells
        )
        viewModel.mutate { profile in
            if let idx = profile.virtualKeyboard.pages.firstIndex(where: { $0.id == page.id }) {
                profile.virtualKeyboard.pages.insert(copy, at: idx + 1)
            } else {
                profile.virtualKeyboard.pages.append(copy)
            }
        }
        selectPage(copy)
    }

    private func restoreBuiltinPage(id: String) {
        guard let builtin = VirtualKeyboardConfig.builtinPage(id: id) else { return }
        viewModel.mutate { profile in
            guard let idx = profile.virtualKeyboard.pages.firstIndex(where: { $0.id == id }) else { return }
            profile.virtualKeyboard.pages[idx] = builtin
            profile.virtualKeyboard.clampInitialCursor()
        }
    }

    private func deletePage(id: String) {
        guard vk.pages.count > 1 else { return }
        viewModel.mutate { profile in
            guard profile.virtualKeyboard.pages.count > 1 else { return }
            profile.virtualKeyboard.pages.removeAll { $0.id == id }
            profile.virtualKeyboard.clampInitialCursor()
        }
    }

    private func createNewPage() {
        let rawName = viewModel.newVKPageName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = rawName.isEmpty ? L10n.tr("vkEditor.page.defaultNewName") : rawName
        let newID = vk.nextAvailablePageID(suggestedName: finalName)

        let newPage: VirtualKeyboardPageSpec
        switch viewModel.newVKPageTemplate {
        case .cloneCurrent:
            let source = viewModel.currentVKPage ?? VirtualKeyboardConfig.rc003Default().pages[0]
            newPage = VirtualKeyboardPageSpec(
                id: newID,
                name: finalName,
                rows: source.rows,
                cols: source.cols,
                cells: source.cells
            )

        case .withModifiers:
            let rows = max(2, min(viewModel.newVKPageRows, 8))
            let cols = VirtualKeyboardConfig.sharedModifierRow.count
            let blank = VirtualKeyboardPageSpec(
                id: newID,
                name: finalName,
                rows: rows,
                cols: cols,
                cells: Array(repeating: .empty, count: rows * cols)
            )
            newPage = blank.applyingSharedModifierRow()

        case .blank:
            let rows = max(1, min(viewModel.newVKPageRows, 8))
            let cols = max(1, min(viewModel.newVKPageCols, 16))
            var cells = Array(repeating: VirtualKeyboardCell.empty, count: rows * cols)
            cells[0] = VirtualKeyboardCell.ansi("Space", key: .space)
            newPage = VirtualKeyboardPageSpec(
                id: newID,
                name: finalName,
                rows: rows,
                cols: cols,
                cells: cells
            )
        }

        viewModel.mutate { profile in
            profile.virtualKeyboard.pages.append(newPage)
        }
        viewModel.showVKNewPageSheet = false
        selectPage(newPage)
    }
}
