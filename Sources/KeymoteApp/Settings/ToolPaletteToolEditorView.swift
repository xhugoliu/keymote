import KeymoteCore
import KeymoteMac
import SwiftUI

/// Visual group & card palette editor + session/key parameters editor
/// for the built-in D-Pad Tool Palette (`ToolID.toolPalette`).
struct ToolPaletteToolEditorView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let palette: KM.PopoverPalette

    private static let curatedSymbols: [String] = [
        "app.dashed", "safari", "terminal", "folder", "note.text", "music.note",
        "rectangle.3.group", "menubar.dock.rectangle", "macwindow.on.rectangle",
        "camera.viewfinder", "magnifyingglass", "lock", "speaker.wave.3",
        "sun.max", "mic", "globe", "playpause", "bolt.horizontal", "gearshape",
    ]

    private var tp: ToolPaletteConfig {
        viewModel.draft.toolPalette
    }

    var body: some View {
        VStack(spacing: 0) {
            paletteSubToolbar
            Rectangle()
                .fill(palette.line)
                .frame(height: KM.Stroke.hairline)

            switch viewModel.paletteEditorMode {
            case .pages:
                pagesWorkspace
            case .params:
                paramsWorkspace
            }
        }
        .sheet(isPresented: $viewModel.showPaletteNewPageSheet) {
            newPageSheet
        }
        .alert(L10n.tr("paletteEditor.page.deleteAlertTitle"), isPresented: Binding<Bool>(
            get: { viewModel.pendingDeletePalettePageID != nil },
            set: { if !$0 { viewModel.pendingDeletePalettePageID = nil } }
        )) {
            Button(L10n.tr("layersTab.cancel"), role: .cancel) {
                viewModel.pendingDeletePalettePageID = nil
            }
            Button(L10n.tr("paletteEditor.page.delete"), role: .destructive) {
                if let pageID = viewModel.pendingDeletePalettePageID {
                    deletePage(id: pageID)
                }
                viewModel.pendingDeletePalettePageID = nil
            }
        } message: {
            if let pageID = viewModel.pendingDeletePalettePageID,
               let page = tp.pages.first(where: { $0.id == pageID }) {
                Text(L10n.tr("paletteEditor.page.deleteConfirm", page.displayName, page.id))
            }
        }
    }

    // MARK: - Sub-Toolbar (Clean Mode Switcher Only; Group Strip Lives Full-Width Below)

    private var paletteSubToolbar: some View {
        HStack(spacing: KM.Space.md) {
            KMSegmentedControl(
                options: PaletteEditorMode.allCases,
                selection: $viewModel.paletteEditorMode,
                palette: palette,
                title: \.title
            )
            .frame(width: 240)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, KM.Space.xl)
        .padding(.vertical, KM.Space.sm)
        .background(palette.canvas)
    }

    private var paletteGroupStrip: some View {
        HStack(spacing: KM.Space.sm) {
            KMHorizontalTabStrip(palette: palette) {
                ForEach(tp.pages, id: \.id) { page in
                    pageTabChip(page)
                }
            }

            Spacer(minLength: KM.Space.xs)

            if let currentPage = viewModel.currentPalettePage {
                Button(L10n.tr("paletteEditor.page.settings")) {
                    viewModel.showPalettePageSettingsPopover.toggle()
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .fixedSize()
                .popover(isPresented: $viewModel.showPalettePageSettingsPopover, arrowEdge: .bottom) {
                    pageSettingsPopover(currentPage)
                }
            }

            Button(L10n.tr("paletteEditor.page.new")) {
                viewModel.newPalettePageName = ""
                viewModel.newPalettePageColumns = 3
                viewModel.showPaletteNewPageSheet = true
            }
            .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
            .fixedSize()
        }
    }

    private func pageTabChip(_ page: ToolPalettePageSpec) -> some View {
        let selected = (viewModel.selectedPalettePageID == page.id)

        return Button {
            selectPage(page)
        } label: {
            HStack(spacing: KM.Space.xxs) {
                Text(page.displayName)
                    .font(KM.TypeScale.label(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? palette.activeInk : palette.inkPrimary)
                    .lineLimit(1)

                Text("\(page.items.count)")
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
            Button(L10n.tr("paletteEditor.page.settings")) {
                selectPage(page)
                viewModel.showPalettePageSettingsPopover = true
            }
            Button(L10n.tr("paletteEditor.page.duplicate")) {
                duplicatePage(page)
            }
            if let builtin = ToolPaletteConfig.builtinPage(id: page.id), builtin != page {
                Button(L10n.tr("paletteEditor.page.restoreBuiltin")) {
                    restoreBuiltinPage(id: page.id)
                }
            }
            if tp.pages.count > 1 {
                Divider()
                Button(L10n.tr("paletteEditor.page.delete"), role: .destructive) {
                    viewModel.pendingDeletePalettePageID = page.id
                }
            }
        }
    }

    private func selectPage(_ page: ToolPalettePageSpec) {
        viewModel.selectedPalettePageID = page.id
        viewModel.selectedPaletteItemIndex = page.items.isEmpty
            ? 0
            : max(0, min(viewModel.selectedPaletteItemIndex, page.items.count - 1))
    }

    // MARK: - Pages & Cards Workspace

    private var pagesWorkspace: some View {
        KMScrollView(palette: palette) {
            VStack(alignment: .leading, spacing: KM.Space.lg) {
                paletteGroupStrip
                if let pageIndex = viewModel.currentPalettePageIndex, pageIndex < tp.pages.count {
                    let page = tp.pages[pageIndex]
                    cardsGridCard(page: page, pageIndex: pageIndex)
                    itemInspectorCard(page: page, pageIndex: pageIndex)
                }
            }
            .padding(.horizontal, KM.Space.xl)
            .padding(.vertical, KM.Space.lg)
        }
    }

    private func cardsGridCard(page: ToolPalettePageSpec, pageIndex: Int) -> some View {
        let cols = max(1, min(page.columns, 5))
        let gridCols = Array(repeating: GridItem(.flexible(), spacing: KM.Space.sm), count: cols)

        return KMSectionCard(
            title: page.displayName,
            badge: "\(page.id) · \(cols) col · \(page.items.count)",
            palette: palette,
            headerAccessory: {
                Button(L10n.tr("paletteEditor.cards.addCard")) {
                    addCard(toPageIndex: pageIndex)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
            }
        ) {
            LazyVGrid(columns: gridCols, spacing: KM.Space.sm) {
                ForEach(Array(page.items.enumerated()), id: \.offset) { idx, item in
                    let isSelected = (viewModel.selectedPaletteItemIndex == idx)
                    cardTile(item: item, index: idx, pageIndex: pageIndex, totalCount: page.items.count, isSelected: isSelected)
                }
            }
        }
    }

    private func cardTile(
        item: ToolPaletteItem,
        index: Int,
        pageIndex: Int,
        totalCount: Int,
        isSelected: Bool
    ) -> some View {
        Button {
            viewModel.selectedPaletteItemIndex = index
        } label: {
            HStack(spacing: KM.Space.sm) {
                Image(systemName: item.resolvedSymbolName)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isSelected ? palette.activeInk : palette.inkPrimary)
                    .frame(width: 22, height: 22)

                VStack(alignment: .leading, spacing: KM.Space.xxxs) {
                    HStack(spacing: KM.Space.xxs) {
                        Text(item.displayTitle)
                            .font(KM.TypeScale.label(.semibold))
                            .foregroundStyle(isSelected ? palette.activeInk : palette.inkPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 0)

                        if !item.dismissAfterTrigger {
                            Text(L10n.tr("palette.badge.stayOpen"))
                                .font(KM.TypeScale.micro(.medium))
                                .foregroundStyle(isSelected ? palette.activeInk.opacity(0.75) : palette.inkMuted)
                                .padding(.horizontal, KM.Space.xxs)
                                .padding(.vertical, 1)
                                .background(
                                    RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                        .fill(isSelected ? palette.activeInk.opacity(0.14) : palette.canvas)
                                )
                        }
                    }

                    Text(item.displaySubtitle)
                        .font(KM.TypeScale.micro(.regular, mono: true))
                        .foregroundStyle(isSelected ? palette.activeInk.opacity(0.72) : palette.inkSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, KM.Space.sm)
            .padding(.vertical, KM.Space.sm)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                    .fill(isSelected ? palette.activeFill : palette.surfaceRaised)
                    .overlay(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .strokeBorder(
                                isSelected ? palette.activeFill : palette.line,
                                lineWidth: isSelected ? KM.Stroke.regular : KM.Stroke.hairline
                            )
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(L10n.tr("paletteEditor.item.movePrev")) {
                moveItem(pageIndex: pageIndex, from: index, delta: -1)
            }
            .disabled(index == 0)

            Button(L10n.tr("paletteEditor.item.moveNext")) {
                moveItem(pageIndex: pageIndex, from: index, delta: 1)
            }
            .disabled(index + 1 >= totalCount)

            Button(L10n.tr("paletteEditor.item.duplicate")) {
                duplicateItem(pageIndex: pageIndex, index: index)
            }

            if totalCount > 1 {
                Divider()
                Button(L10n.tr("paletteEditor.item.delete"), role: .destructive) {
                    deleteItem(pageIndex: pageIndex, index: index)
                }
            }
        }
    }

    // MARK: - Card Inspector

    @ViewBuilder
    private func itemInspectorCard(page: ToolPalettePageSpec, pageIndex: Int) -> some View {
        let safeIdx = max(0, min(viewModel.selectedPaletteItemIndex, max(0, page.items.count - 1)))
        if safeIdx < page.items.count {
            let item = page.items[safeIdx]
            let availableLayers = viewModel.draft.keymap.allOrderedLayerIDs.compactMap { viewModel.draft.keymap.layers[$0] }

            KMSectionCard(
                title: L10n.tr("paletteEditor.item.title"),
                badge: "#\(safeIdx + 1) · \(item.id)",
                palette: palette,
                headerAccessory: {
                    HStack(spacing: KM.Space.xs) {
                        Button {
                            moveItem(pageIndex: pageIndex, from: safeIdx, delta: -1)
                        } label: {
                            Image(systemName: "arrow.left")
                                .font(KM.TypeScale.caption(.medium))
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                        .disabled(safeIdx == 0)
                        .help(L10n.tr("paletteEditor.item.movePrev"))

                        Button {
                            moveItem(pageIndex: pageIndex, from: safeIdx, delta: 1)
                        } label: {
                            Image(systemName: "arrow.right")
                                .font(KM.TypeScale.caption(.medium))
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                        .disabled(safeIdx + 1 >= page.items.count)
                        .help(L10n.tr("paletteEditor.item.moveNext"))

                        Button(L10n.tr("paletteEditor.item.duplicate")) {
                            duplicateItem(pageIndex: pageIndex, index: safeIdx)
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                        Button(L10n.tr("paletteEditor.item.delete")) {
                            deleteItem(pageIndex: pageIndex, index: safeIdx)
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                        .disabled(page.items.count <= 1)
                    }
                }
            ) {
                VStack(alignment: .leading, spacing: KM.Space.md) {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: KM.Space.lg),
                            GridItem(.flexible(), spacing: KM.Space.lg),
                        ],
                        spacing: KM.Space.xs
                    ) {
                        KMFormRow(label: L10n.tr("paletteEditor.item.nameLabel"), palette: palette, labelWidth: 72) {
                            KMTextField(
                                placeholder: L10n.tr("paletteEditor.item.namePlaceholder"),
                                text: Binding<String>(
                                    get: { item.displayTitle },
                                    set: { input in
                                        let stored = ToolPaletteLocalization.canonicalItemTitleIfMatchingDefault(input)
                                        updateItem(pageIndex: pageIndex, itemIndex: safeIdx, coalesceKey: "tp.title.\(pageIndex).\(safeIdx)") {
                                            $0.title = stored
                                        }
                                    }
                                ),
                                palette: palette
                            )
                        }

                        KMFormRow(label: L10n.tr("paletteEditor.item.subtitleLabel"), palette: palette, labelWidth: 72) {
                            KMTextField(
                                placeholder: L10n.tr("paletteEditor.item.subtitlePlaceholder"),
                                text: Binding<String>(
                                    get: { item.subtitle ?? "" },
                                    set: { input in
                                        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
                                        updateItem(pageIndex: pageIndex, itemIndex: safeIdx, coalesceKey: "tp.sub.\(pageIndex).\(safeIdx)") {
                                            $0.subtitle = trimmed.isEmpty ? nil : input
                                        }
                                    }
                                ),
                                palette: palette
                            )
                        }
                    }

                    KMFormRow(label: L10n.tr("paletteEditor.item.symbolLabel"), palette: palette, labelWidth: 72) {
                        HStack(spacing: KM.Space.xs) {
                            Image(systemName: item.resolvedSymbolName)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(palette.inkPrimary)
                                .frame(width: KM.Layout.settingsControlHeight, height: KM.Layout.settingsControlHeight)
                                .background(
                                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                        .fill(palette.canvas)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                                .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                                        )
                                )

                            KMTextField(
                                placeholder: L10n.tr("paletteEditor.item.symbolPlaceholder"),
                                text: Binding<String>(
                                    get: { item.symbolName ?? "" },
                                    set: { input in
                                        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
                                        updateItem(pageIndex: pageIndex, itemIndex: safeIdx, coalesceKey: "tp.sym.\(pageIndex).\(safeIdx)") {
                                            $0.symbolName = trimmed.isEmpty ? nil : trimmed
                                        }
                                    }
                                ),
                                palette: palette,
                                mono: true
                            )

                            Menu {
                                Button(L10n.tr("paletteEditor.item.symbolAuto")) {
                                    updateItem(pageIndex: pageIndex, itemIndex: safeIdx) { $0.symbolName = nil }
                                }
                                Divider()
                                ForEach(Self.curatedSymbols, id: \.self) { sym in
                                    Button {
                                        updateItem(pageIndex: pageIndex, itemIndex: safeIdx) { $0.symbolName = sym }
                                    } label: {
                                        Label(sym, systemImage: sym)
                                    }
                                }
                            } label: {
                                Image(systemName: "square.grid.3x3")
                                    .font(KM.TypeScale.caption(.medium))
                                    .foregroundStyle(palette.inkPrimary)
                                    .frame(width: KM.Layout.settingsControlHeight, height: KM.Layout.settingsControlHeight)
                                    .background(
                                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                            .fill(palette.surfaceRaised)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                                    .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                                            )
                                    )
                            }
                            .menuStyle(.button)
                            .buttonStyle(.plain)
                            .menuIndicator(.hidden)
                        }
                    }

                    KMCheckboxRow(
                        title: L10n.tr("paletteEditor.item.dismissAfterTrigger"),
                        isOn: Binding<Bool>(
                            get: { item.dismissAfterTrigger },
                            set: { val in
                                updateItem(pageIndex: pageIndex, itemIndex: safeIdx) { $0.dismissAfterTrigger = val }
                            }
                        ),
                        palette: palette
                    )

                    Rectangle()
                        .fill(palette.line)
                        .frame(height: KM.Stroke.hairline)

                    ActionEditorView(
                        action: Binding<Action>(
                            get: { item.action },
                            set: { newAction in
                                updateItem(pageIndex: pageIndex, itemIndex: safeIdx) { $0.action = newAction }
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
        }
    }

    // MARK: - Group Settings Popover & New Group Sheet

    private func pageSettingsPopover(_ page: ToolPalettePageSpec) -> some View {
        let pageIndex = tp.pages.firstIndex { $0.id == page.id } ?? 0
        let builtin = ToolPaletteConfig.builtinPage(id: page.id)

        return VStack(alignment: .leading, spacing: KM.Space.md) {
            HStack {
                Text(L10n.tr("paletteEditor.page.title"))
                    .font(KM.TypeScale.body(.semibold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Text(page.id)
                    .font(KM.TypeScale.micro(.regular, mono: true))
                    .foregroundStyle(palette.inkMuted)
            }

            KMFormRow(label: L10n.tr("paletteEditor.page.name"), palette: palette, labelWidth: 64) {
                KMTextField(
                    placeholder: L10n.tr("paletteEditor.page.namePlaceholder"),
                    text: Binding<String>(
                        get: { page.displayName },
                        set: { input in
                            let canonical = ToolPaletteLocalization.canonicalPageNameIfMatchingDefault(id: page.id, displayInput: input)
                            viewModel.mutate(coalesceKey: "tp.page.name.\(page.id)") { profile in
                                guard let idx = profile.toolPalette.pages.firstIndex(where: { $0.id == page.id }) else { return }
                                profile.toolPalette.pages[idx].name = canonical
                            }
                        }
                    ),
                    palette: palette
                )
            }

            KMFormRow(label: L10n.tr("paletteEditor.page.columns"), palette: palette, labelWidth: 64) {
                KMStepperPill(
                    value: Binding<Int>(
                        get: { page.columns },
                        set: { newCols in
                            viewModel.mutate { profile in
                                guard let idx = profile.toolPalette.pages.firstIndex(where: { $0.id == page.id }) else { return }
                                profile.toolPalette.pages[idx].columns = newCols
                            }
                        }
                    ),
                    range: 1...5,
                    step: 1,
                    unit: "",
                    palette: palette
                )
            }

            if tp.pages.count > 1 {
                HStack(spacing: KM.Space.xs) {
                    Text(L10n.tr("paletteEditor.page.order"))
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
                    .disabled(pageIndex + 1 >= tp.pages.count)
                }
            }

            Rectangle()
                .fill(palette.line)
                .frame(height: KM.Stroke.hairline)

            HStack(spacing: KM.Space.xs) {
                Button(L10n.tr("paletteEditor.page.duplicate")) {
                    viewModel.showPalettePageSettingsPopover = false
                    duplicatePage(page)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                if let builtin, builtin != page {
                    Button(L10n.tr("paletteEditor.page.restoreBuiltin")) {
                        viewModel.showPalettePageSettingsPopover = false
                        restoreBuiltinPage(id: page.id)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                }

                Spacer(minLength: 0)

                if tp.pages.count > 1 {
                    Button(L10n.tr("paletteEditor.page.delete")) {
                        viewModel.showPalettePageSettingsPopover = false
                        viewModel.pendingDeletePalettePageID = page.id
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                }
            }
        }
        .padding(KM.Space.lg)
        .frame(width: 312)
        .background(palette.canvas)
    }

    private var newPageSheet: some View {
        VStack(alignment: .leading, spacing: KM.Space.md) {
            Text(L10n.tr("paletteEditor.page.newSheetTitle"))
                .font(KM.TypeScale.title(.semibold))
                .foregroundStyle(palette.inkPrimary)

            KMFormRow(label: L10n.tr("paletteEditor.page.name"), palette: palette, labelWidth: 72) {
                KMTextField(
                    placeholder: L10n.tr("paletteEditor.page.newSheetPlaceholder"),
                    text: $viewModel.newPalettePageName,
                    palette: palette,
                    onSubmit: { createNewPage() }
                )
            }

            KMFormRow(label: L10n.tr("paletteEditor.page.columns"), palette: palette, labelWidth: 72) {
                KMStepperPill(
                    value: $viewModel.newPalettePageColumns,
                    range: 1...5,
                    step: 1,
                    unit: "",
                    palette: palette
                )
            }

            HStack {
                Spacer()
                Button(L10n.tr("layersTab.cancel")) {
                    viewModel.showPaletteNewPageSheet = false
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette))

                Button(L10n.tr("paletteEditor.page.create")) {
                    createNewPage()
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, prominent: true))
            }
        }
        .padding(KM.Space.xl)
        .frame(width: 420)
        .background(palette.canvas)
    }

    // MARK: - Behavior & Physical Keys Workspace

    private var paramsWorkspace: some View {
        KMScrollView(palette: palette) {
            VStack(alignment: .leading, spacing: KM.Space.lg) {
                behaviorCard
                controlKeysCard
                ToolFallbackKeysCard(
                    toolID: .toolPalette,
                    viewModel: viewModel,
                    palette: palette
                )
            }
            .padding(.horizontal, KM.Space.xl)
            .padding(.vertical, KM.Space.lg)
        }
    }

    private var behaviorCard: some View {
        KMSectionCard(
            title: L10n.tr("paletteEditor.params.behaviorTitle"),
            subtitle: L10n.tr("paletteEditor.params.behaviorSubtitle"),
            palette: palette
        ) {
            VStack(alignment: .leading, spacing: KM.Space.md) {
                KMCheckboxRow(
                    title: L10n.tr("paletteEditor.params.rememberLastSelection"),
                    isOn: Binding<Bool>(
                        get: { tp.rememberLastSelection },
                        set: { val in viewModel.mutate { $0.toolPalette.rememberLastSelection = val } }
                    ),
                    palette: palette,
                    font: KM.TypeScale.label(.regular)
                )

                HStack(spacing: KM.Space.xl) {
                    HStack(spacing: KM.Space.sm) {
                        Text(L10n.tr("paletteEditor.params.repeatDelayMs"))
                            .font(KM.TypeScale.caption(.medium))
                            .foregroundStyle(palette.inkSecondary)
                        KMStepperPill(
                            value: Binding<Int>(
                                get: { tp.repeatDelayMs },
                                set: { val in
                                    viewModel.mutate(coalesceKey: "tp.repDelay") { $0.toolPalette.repeatDelayMs = val }
                                }
                            ),
                            range: 80...1000,
                            step: 20,
                            unit: "ms",
                            palette: palette
                        )
                    }

                    HStack(spacing: KM.Space.sm) {
                        Text(L10n.tr("paletteEditor.params.repeatIntervalMs"))
                            .font(KM.TypeScale.caption(.medium))
                            .foregroundStyle(palette.inkSecondary)
                        KMStepperPill(
                            value: Binding<Int>(
                                get: { tp.repeatIntervalMs },
                                set: { val in
                                    viewModel.mutate(coalesceKey: "tp.repInt") { $0.toolPalette.repeatIntervalMs = val }
                                }
                            ),
                            range: 30...400,
                            step: 5,
                            unit: "ms",
                            palette: palette
                        )
                    }

                    Spacer()
                }
            }
        }
    }

    private var controlKeysCard: some View {
        KMSectionCard(
            title: L10n.tr("paletteEditor.params.keysTitle"),
            subtitle: L10n.tr("paletteEditor.params.keysSubtitle"),
            palette: palette
        ) {
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: KM.Space.lg),
                    GridItem(.flexible(), spacing: KM.Space.lg),
                ],
                spacing: KM.Space.sm
            ) {
                KMFormRow(label: L10n.tr("paletteEditor.params.confirmKey"), palette: palette, labelWidth: 120) {
                    RC003KeyPicker(
                        selection: Binding<KeyID>(get: { tp.confirmKey }, set: { k in viewModel.mutate { $0.toolPalette.confirmKey = k } }),
                        palette: palette
                    )
                }
                KMFormRow(label: L10n.tr("paletteEditor.params.keepOpenKey"), palette: palette, labelWidth: 120) {
                    RC003OptionalKeyPicker(
                        selection: Binding<KeyID?>(get: { tp.keepOpenTriggerKey }, set: { k in viewModel.mutate { $0.toolPalette.keepOpenTriggerKey = k } }),
                        palette: palette
                    )
                }
                KMFormRow(label: L10n.tr("paletteEditor.params.closeKey"), palette: palette, labelWidth: 120) {
                    RC003KeyPicker(
                        selection: Binding<KeyID>(get: { tp.closeKey }, set: { k in viewModel.mutate { $0.toolPalette.closeKey = k } }),
                        palette: palette
                    )
                }
                KMFormRow(label: L10n.tr("paletteEditor.params.altCloseKey"), palette: palette, labelWidth: 120) {
                    RC003OptionalKeyPicker(
                        selection: Binding<KeyID?>(get: { tp.altCloseKey }, set: { k in viewModel.mutate { $0.toolPalette.altCloseKey = k } }),
                        palette: palette
                    )
                }
                KMFormRow(label: L10n.tr("paletteEditor.params.prevPageKey"), palette: palette, labelWidth: 120) {
                    RC003KeyPicker(
                        selection: Binding<KeyID>(get: { tp.prevPageKey }, set: { k in viewModel.mutate { $0.toolPalette.prevPageKey = k } }),
                        palette: palette
                    )
                }
                KMFormRow(label: L10n.tr("paletteEditor.params.nextPageKey"), palette: palette, labelWidth: 120) {
                    RC003KeyPicker(
                        selection: Binding<KeyID>(get: { tp.nextPageKey }, set: { k in viewModel.mutate { $0.toolPalette.nextPageKey = k } }),
                        palette: palette
                    )
                }
                KMFormRow(label: L10n.tr("paletteEditor.params.nextMonitorKey"), palette: palette, labelWidth: 120) {
                    RC003KeyPicker(
                        selection: Binding<KeyID>(get: { tp.nextMonitorKey }, set: { k in viewModel.mutate { $0.toolPalette.nextMonitorKey = k } }),
                        palette: palette
                    )
                }
            }
        }
    }

    // MARK: - Mutation Helpers

    private func updateItem(
        pageIndex: Int,
        itemIndex: Int,
        coalesceKey: String? = nil,
        _ transform: (inout ToolPaletteItem) -> Void
    ) {
        viewModel.mutate(coalesceKey: coalesceKey) { profile in
            guard pageIndex < profile.toolPalette.pages.count,
                  itemIndex < profile.toolPalette.pages[pageIndex].items.count else { return }
            transform(&profile.toolPalette.pages[pageIndex].items[itemIndex])
        }
    }

    private func addCard(toPageIndex pageIndex: Int) {
        guard pageIndex < tp.pages.count else { return }
        let defaultTitle = L10n.tr("paletteEditor.cards.defaultTitle")
        let itemID = tp.pages[pageIndex].nextAvailableItemID(suggestedTitle: defaultTitle)
        let newItem = ToolPaletteItem(
            id: itemID,
            title: defaultTitle,
            action: .os(.missionControl),
            dismissAfterTrigger: true
        )
        viewModel.mutate { profile in
            guard pageIndex < profile.toolPalette.pages.count else { return }
            profile.toolPalette.pages[pageIndex].items.append(newItem)
        }
        viewModel.selectedPaletteItemIndex = max(0, viewModel.draft.toolPalette.pages[pageIndex].items.count - 1)
    }

    private func moveItem(pageIndex: Int, from index: Int, delta: Int) {
        guard pageIndex < tp.pages.count else { return }
        let target = index + delta
        guard index >= 0, target >= 0, index < tp.pages[pageIndex].items.count, target < tp.pages[pageIndex].items.count else { return }
        viewModel.mutate { profile in
            guard pageIndex < profile.toolPalette.pages.count else { return }
            profile.toolPalette.pages[pageIndex].items.swapAt(index, target)
        }
        viewModel.selectedPaletteItemIndex = target
    }

    private func duplicateItem(pageIndex: Int, index: Int) {
        guard pageIndex < tp.pages.count, index < tp.pages[pageIndex].items.count else { return }
        let original = tp.pages[pageIndex].items[index]
        let copyTitle = L10n.tr("paletteEditor.cards.copySuffix", original.displayTitle)
        let newID = tp.pages[pageIndex].nextAvailableItemID(suggestedTitle: copyTitle)
        let copy = ToolPaletteItem(
            id: newID,
            title: copyTitle,
            subtitle: original.subtitle,
            symbolName: original.symbolName,
            action: original.action,
            dismissAfterTrigger: original.dismissAfterTrigger
        )
        viewModel.mutate { profile in
            guard pageIndex < profile.toolPalette.pages.count else { return }
            profile.toolPalette.pages[pageIndex].items.insert(copy, at: index + 1)
        }
        viewModel.selectedPaletteItemIndex = index + 1
    }

    private func deleteItem(pageIndex: Int, index: Int) {
        guard pageIndex < tp.pages.count, tp.pages[pageIndex].items.count > 1, index < tp.pages[pageIndex].items.count else { return }
        viewModel.mutate { profile in
            guard pageIndex < profile.toolPalette.pages.count,
                  profile.toolPalette.pages[pageIndex].items.count > 1 else { return }
            profile.toolPalette.pages[pageIndex].items.remove(at: index)
        }
        let nextCount = viewModel.draft.toolPalette.pages[pageIndex].items.count
        viewModel.selectedPaletteItemIndex = max(0, min(index, nextCount - 1))
    }

    private func movePage(at index: Int, delta: Int) {
        let target = index + delta
        guard index >= 0, target >= 0, index < tp.pages.count, target < tp.pages.count else { return }
        viewModel.mutate { profile in
            profile.toolPalette.pages.swapAt(index, target)
        }
    }

    private func duplicatePage(_ page: ToolPalettePageSpec) {
        let copyName = L10n.tr("paletteEditor.page.copySuffix", page.displayName)
        let newID = tp.nextAvailablePageID(suggestedName: copyName)
        let copy = ToolPalettePageSpec(id: newID, name: copyName, columns: page.columns, items: page.items)
        viewModel.mutate { profile in
            if let idx = profile.toolPalette.pages.firstIndex(where: { $0.id == page.id }) {
                profile.toolPalette.pages.insert(copy, at: idx + 1)
            } else {
                profile.toolPalette.pages.append(copy)
            }
        }
        selectPage(copy)
    }

    private func restoreBuiltinPage(id: String) {
        guard let builtin = ToolPaletteConfig.builtinPage(id: id) else { return }
        viewModel.mutate { profile in
            guard let idx = profile.toolPalette.pages.firstIndex(where: { $0.id == id }) else { return }
            profile.toolPalette.pages[idx] = builtin
        }
        viewModel.selectedPaletteItemIndex = 0
    }

    private func deletePage(id: String) {
        guard tp.pages.count > 1 else { return }
        viewModel.mutate { profile in
            guard profile.toolPalette.pages.count > 1 else { return }
            profile.toolPalette.pages.removeAll { $0.id == id }
        }
    }

    private func createNewPage() {
        let rawName = viewModel.newPalettePageName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = rawName.isEmpty ? L10n.tr("paletteEditor.page.defaultNewName") : rawName
        let newID = tp.nextAvailablePageID(suggestedName: finalName)
        let firstItem = ToolPaletteItem(
            id: "item_1",
            title: L10n.tr("paletteEditor.cards.defaultTitle"),
            action: .os(.missionControl),
            dismissAfterTrigger: true
        )
        let newPage = ToolPalettePageSpec(
            id: newID,
            name: finalName,
            columns: viewModel.newPalettePageColumns,
            items: [firstItem]
        )
        viewModel.mutate { profile in
            profile.toolPalette.pages.append(newPage)
        }
        viewModel.showPaletteNewPageSheet = false
        selectPage(newPage)
    }
}
