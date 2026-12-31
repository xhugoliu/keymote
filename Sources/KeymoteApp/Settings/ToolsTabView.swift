import KeymoteCore
import SwiftUI

/// Unified 「工具」 tab inside the Settings window covering all 3 built-in interactive tools:
/// Grid Pointer (topology/levels + interactive preview + action cycle + control keys),
/// Virtual Keyboard (page/cell matrix editor + dock/timing/keys), and App Switcher (fallback keys).
struct ToolsTabView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let palette: KM.PopoverPalette

    var body: some View {
        VStack(spacing: 0) {
            topToolBar
            Rectangle()
                .fill(palette.line)
                .frame(height: KM.Stroke.hairline)

            switch viewModel.selectedToolsSubtab {
            case .gridPointer:
                GridPointerToolEditorView(viewModel: viewModel, palette: palette)
            case .virtualKeyboard:
                VirtualKeyboardToolEditorView(viewModel: viewModel, palette: palette)
            case .toolPalette:
                ToolPaletteToolEditorView(viewModel: viewModel, palette: palette)
            case .appSwitcher:
                appSwitcherEditor
            }
        }
    }

    // MARK: - Single Unified 52pt Tool Header (Tool List Lives in Sidebar Submenu)

    private var topToolBar: some View {
        let currentTool = viewModel.selectedToolsSubtab
        let toolID = currentTool.toolID
        let toolIcon = viewModel.draft.iconName(for: toolID)
        let toolName = viewModel.draft.displayName(for: toolID)
        let canReset = canResetSelectedTool
        let isPalettePreviewOpen = (viewModel.snapshot.hud.activeToolID == .toolPalette)

        return HStack(spacing: KM.Space.md) {
            HStack(spacing: KM.Space.sm) {
                Image(systemName: toolIcon)
                    .font(KM.TypeScale.body(.semibold))
                    .foregroundStyle(palette.inkPrimary)

                Text(toolName)
                    .font(KM.TypeScale.title(.semibold))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
            }

            if currentTool == .virtualKeyboard {
                KMSegmentedControl(
                    options: VKEditorMode.allCases,
                    selection: $viewModel.vkEditorMode,
                    palette: palette,
                    title: \.title
                )
                .frame(width: 232)
            } else if currentTool == .toolPalette {
                KMSegmentedControl(
                    options: PaletteEditorMode.allCases,
                    selection: $viewModel.paletteEditorMode,
                    palette: palette,
                    title: \.title
                )
                .frame(width: 232)
            }

            Spacer(minLength: KM.Space.sm)

            Button(L10n.tr("toolsTab.customize")) {
                viewModel.focusIconCategory(for: toolIcon, fallback: .tools)
                viewModel.showToolIdentityPopover.toggle()
            }
            .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
            .fixedSize()
            .popover(isPresented: $viewModel.showToolIdentityPopover, arrowEdge: .bottom) {
                toolIdentityPopover(for: toolID)
            }

            if currentTool == .toolPalette {
                Button(isPalettePreviewOpen ? L10n.tr("paletteEditor.closePreview") : L10n.tr("paletteEditor.previewOverlay")) {
                    if isPalettePreviewOpen {
                        viewModel.appViewModel.runtime.closeActiveTool()
                    } else {
                        viewModel.flushPendingSaveImmediately()
                        viewModel.appViewModel.runtime.performAction(.engine(.openTool(.toolPalette)))
                    }
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, prominent: isPalettePreviewOpen, compact: true))
                .fixedSize()
            }

            Button(L10n.tr("toolsTab.resetTool")) {
                resetSelectedTool()
            }
            .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
            .disabled(!canReset)
            .opacity(canReset ? 1.0 : 0.45)
        }
        .padding(.horizontal, KM.Space.xl)
        .frame(height: KM.Layout.settingsHeaderHeight)
    }

    private func toolIdentityPopover(for toolID: ToolID) -> some View {
        let customName = viewModel.draft.customToolName(for: toolID)
        let customIcon = viewModel.draft.customToolIcon(for: toolID)
        let resolvedIcon = viewModel.draft.iconName(for: toolID)
        let hasCustomIdentity = (customName != nil || customIcon != nil)

        return VStack(alignment: .leading, spacing: KM.Space.md) {
            HStack {
                Text(L10n.tr("toolsTab.popover.title"))
                    .font(KM.TypeScale.body(.semibold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Text(toolID.rawValue)
                    .font(KM.TypeScale.micro(.regular, mono: true))
                    .foregroundStyle(palette.inkMuted)
            }

            KMFormRow(label: L10n.tr("toolsTab.popover.displayName"), palette: palette, labelWidth: 64) {
                KMTextField(
                    placeholder: L10n.tr("toolsTab.popover.namePlaceholder", toolID.displayName),
                    text: Binding<String>(
                        get: { viewModel.draft.customToolName(for: toolID) ?? "" },
                        set: { nextName in
                            viewModel.mutate(coalesceKey: "tool.name.\(toolID.rawValue)") { profile in
                                profile.setToolName(nextName, for: toolID)
                            }
                        }
                    ),
                    palette: palette
                )
            }

            VStack(alignment: .leading, spacing: KM.Space.xs) {
                Text(L10n.tr("iconPicker.label"))
                    .font(KM.TypeScale.caption(.medium))
                    .foregroundStyle(palette.inkSecondary)

                KMIconPickerGrid(
                    selectedIcon: customIcon,
                    resolvedIcon: resolvedIcon,
                    resetLabel: L10n.tr("iconPicker.resetDefault"),
                    category: $viewModel.selectedIconCategory,
                    palette: palette
                ) { nextIcon in
                    viewModel.mutate(coalesceKey: "tool.icon.\(toolID.rawValue)") { profile in
                        profile.setToolIcon(nextIcon, for: toolID)
                    }
                }
            }

            if hasCustomIdentity {
                Rectangle()
                    .fill(palette.line)
                    .frame(height: KM.Stroke.hairline)

                HStack {
                    Spacer()
                    Button(L10n.tr("toolsTab.popover.resetIdentity")) {
                        viewModel.mutate { profile in
                            profile.setToolName(nil, for: toolID)
                            profile.setToolIcon(nil, for: toolID)
                        }
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                }
            }
        }
        .padding(KM.Space.lg)
        .frame(width: 344)
        .background(palette.canvas)
    }

    private var canResetSelectedTool: Bool {
        let builtin = KeymoteProfile.builtinDefault()
        switch viewModel.selectedToolsSubtab {
        case .gridPointer:
            return viewModel.draft.gridPointer != builtin.gridPointer
                || (viewModel.draft.toolFallbackKeys[.gridPointer] ?? []) != (builtin.toolFallbackKeys[.gridPointer] ?? [])
        case .virtualKeyboard:
            return viewModel.draft.virtualKeyboard != builtin.virtualKeyboard
                || (viewModel.draft.toolFallbackKeys[.virtualKeyboard] ?? []) != (builtin.toolFallbackKeys[.virtualKeyboard] ?? [])
        case .toolPalette:
            return viewModel.draft.toolPalette != builtin.toolPalette
                || (viewModel.draft.toolFallbackKeys[.toolPalette] ?? []) != (builtin.toolFallbackKeys[.toolPalette] ?? [])
        case .appSwitcher:
            return viewModel.draft.appSwitcher != builtin.appSwitcher
                || (viewModel.draft.toolFallbackKeys[.appSwitcher] ?? []) != (builtin.toolFallbackKeys[.appSwitcher] ?? [])
        }
    }

    private func resetSelectedTool() {
        let builtin = KeymoteProfile.builtinDefault()
        viewModel.mutate { profile in
            switch viewModel.selectedToolsSubtab {
            case .gridPointer:
                profile.gridPointer = builtin.gridPointer
                profile.toolFallbackKeys[.gridPointer] = builtin.toolFallbackKeys[.gridPointer]
            case .virtualKeyboard:
                profile.virtualKeyboard = builtin.virtualKeyboard
                profile.toolFallbackKeys[.virtualKeyboard] = builtin.toolFallbackKeys[.virtualKeyboard]
            case .toolPalette:
                profile.toolPalette = builtin.toolPalette
                profile.toolFallbackKeys[.toolPalette] = builtin.toolFallbackKeys[.toolPalette]
            case .appSwitcher:
                profile.appSwitcher = builtin.appSwitcher
                profile.toolFallbackKeys[.appSwitcher] = builtin.toolFallbackKeys[.appSwitcher]
            }
        }
    }

    // MARK: - App Switcher Sub-View

    private var appSwitcherEditor: some View {
        let hasVoiceFallback = viewModel.draft.toolFallbackKeys[.appSwitcher]?.contains(.voice) == true

        return KMScrollView(palette: palette) {
            VStack(alignment: .leading, spacing: KM.Space.lg) {
                KMSectionCard(
                    title: L10n.tr("toolsTab.switcher.title"),
                    badge: "⌘Tab",
                    subtitle: L10n.tr("toolsTab.switcher.subtitle"),
                    palette: palette
                ) {
                    VStack(alignment: .leading, spacing: KM.Space.sm) {
                        HStack(spacing: KM.Space.sm) {
                            RC003LegendSegment([.up, .down, .left, .right], label: L10n.tr("switcher.pill.select"), iconSize: 12, palette: palette)
                            RC003LegendDot(palette: palette)
                            RC003LegendSegment([.volUp, .volDown, .menu], label: L10n.tr("switcher.pill.select"), iconSize: 12, palette: palette)
                            RC003LegendDot(palette: palette)
                            RC003LegendSegment([.ok], label: L10n.tr("switcher.pill.confirm"), iconSize: 12, palette: palette)
                            RC003LegendDot(palette: palette)
                            RC003LegendSegment([.back], label: L10n.tr("switcher.pill.cancel"), iconSize: 12, palette: palette)
                            RC003LegendDot(palette: palette)
                            RC003LegendSegment([.home], label: L10n.tr("switcher.pill.hide"), iconSize: 12, palette: palette)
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

                        HStack(spacing: KM.Space.xs) {
                            RC003KeyIcon(key: .tv, size: 13)
                                .foregroundStyle(palette.inkPrimary)
                            Text(L10n.tr("toolsTab.switcher.triggerTitle"))
                                .font(KM.TypeScale.label(.semibold))
                                .foregroundStyle(palette.inkPrimary)
                        }

                        Text(L10n.tr("toolsTab.switcher.triggerNote"))
                            .font(KM.TypeScale.caption(.regular))
                            .foregroundStyle(palette.inkSecondary)
                    }
                }

                ToolFallbackKeysCard(
                    toolID: .appSwitcher,
                    viewModel: viewModel,
                    palette: palette,
                    extraWarning: hasVoiceFallback ? L10n.tr("toolsTab.switcher.voiceWarning") : nil
                )
            }
            .padding(.horizontal, KM.Space.xl)
            .padding(.vertical, KM.Space.lg)
        }
    }
}

// MARK: - Shared Tool Editor Controls (RC003 Pickers, Modifier Picker & Fallback Key Chips)

struct RC003KeyPicker: View {
    @Binding var selection: KeyID
    let palette: KM.PopoverPalette

    private var options: [KeyID] {
        var list = RC003HardwareSpec.descriptors.map(\.key)
        if !list.contains(selection) {
            list.append(selection)
        }
        return list
    }

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { key in
                Button {
                    selection = key
                } label: {
                    if let img = RC003IconLibrary.templateImage(for: key, size: 13) {
                        Image(nsImage: img)
                    }
                    Text(key.localizedShortLabel)
                }
            }
        } label: {
            HStack(spacing: KM.Space.xs) {
                RC003KeyIcon(key: selection, size: 12)
                    .foregroundStyle(palette.inkPrimary)

                Text(selection.localizedShortLabel)
                    .font(KM.TypeScale.label(.medium))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: KM.Space.xs)

                Image(systemName: "chevron.up.chevron.down")
                    .font(KM.TypeScale.micro(.semibold))
                    .foregroundStyle(palette.inkMuted)
            }
            .padding(.horizontal, KM.Space.sm)
            .frame(height: KM.Layout.settingsControlHeight)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                    .fill(palette.surfaceRaised)
                    .overlay(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                    )
            )
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }
}

struct RC003OptionalKeyPicker: View {
    @Binding var selection: KeyID?
    let palette: KM.PopoverPalette

    private var options: [KeyID] {
        var list = RC003HardwareSpec.descriptors.map(\.key)
        if let sel = selection, !list.contains(sel) {
            list.append(sel)
        }
        return list
    }

    var body: some View {
        Menu {
            Button {
                selection = nil
            } label: {
                Text(L10n.tr("gridEditor.params.keyNone"))
            }

            Divider()

            ForEach(options, id: \.self) { key in
                Button {
                    selection = key
                } label: {
                    if let img = RC003IconLibrary.templateImage(for: key, size: 13) {
                        Image(nsImage: img)
                    }
                    Text(key.localizedShortLabel)
                }
            }
        } label: {
            HStack(spacing: KM.Space.xs) {
                if let key = selection {
                    RC003KeyIcon(key: key, size: 12)
                        .foregroundStyle(palette.inkPrimary)
                    Text(key.localizedShortLabel)
                        .font(KM.TypeScale.label(.medium))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text(L10n.tr("gridEditor.params.keyNone"))
                        .font(KM.TypeScale.label(.regular))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                }

                Spacer(minLength: KM.Space.xs)

                Image(systemName: "chevron.up.chevron.down")
                    .font(KM.TypeScale.micro(.semibold))
                    .foregroundStyle(palette.inkMuted)
            }
            .padding(.horizontal, KM.Space.sm)
            .frame(height: KM.Layout.settingsControlHeight)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                    .fill(palette.surfaceRaised)
                    .overlay(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                    )
            )
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }
}

struct ModifierKeyPicker: View {
    @Binding var selection: ModifierKey
    let palette: KM.PopoverPalette

    var body: some View {
        KMMenuPicker(
            options: VirtualKeyboardConfig.canonicalModifierOrder,
            selection: $selection,
            palette: palette
        ) { mod in
            let sym = mod.shortSymbol
            let dsl = KeyChordDSL.formatModifier(mod)
            return sym.lowercased() == dsl.lowercased() ? sym : "\(sym) (\(dsl))"
        }
    }
}

struct ToolFallbackKeysCard: View {
    let toolID: ToolID
    @ObservedObject var viewModel: SettingsViewModel
    let palette: KM.PopoverPalette
    var extraWarning: String? = nil

    private var selectedKeys: Set<KeyID> {
        viewModel.draft.toolFallbackKeys[toolID] ?? []
    }

    var body: some View {
        let keys = selectedKeys
        let badgeText = keys.isEmpty ? nil : "\(keys.count)"

        return KMSectionCard(
            title: L10n.tr("toolsTab.fallback.title"),
            badge: badgeText,
            subtitle: L10n.tr("toolsTab.fallback.subtitle"),
            palette: palette
        ) {
            VStack(alignment: .leading, spacing: KM.Space.sm) {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 84, maximum: 120), spacing: KM.Space.xs)],
                    spacing: KM.Space.xs
                ) {
                    ForEach(RC003HardwareSpec.descriptors, id: \.key) { desc in
                        let isOn = keys.contains(desc.key)
                        Button {
                            viewModel.mutate { profile in
                                var set = profile.toolFallbackKeys[toolID] ?? []
                                if set.contains(desc.key) {
                                    set.remove(desc.key)
                                } else {
                                    set.insert(desc.key)
                                }
                                profile.toolFallbackKeys[toolID] = set
                            }
                        } label: {
                            HStack(spacing: KM.Space.xxs) {
                                RC003KeyIcon(key: desc.key, size: 12)
                                    .foregroundStyle(isOn ? palette.activeInk : palette.inkSecondary)
                                Text(desc.key.localizedShortLabel)
                                    .font(KM.TypeScale.caption(isOn ? .semibold : .medium))
                                    .foregroundStyle(isOn ? palette.activeInk : palette.inkPrimary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, KM.Space.xs)
                            .padding(.horizontal, KM.Space.xs)
                            .background(
                                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                    .fill(isOn ? palette.activeFill : palette.canvas)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                            .strokeBorder(isOn ? palette.activeFill : palette.line, lineWidth: KM.Stroke.hairline)
                                    )
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if keys.isEmpty {
                    Text(L10n.tr("toolsTab.fallback.none"))
                        .font(KM.TypeScale.micro(.regular))
                        .foregroundStyle(palette.inkMuted)
                }

                if let extraWarning {
                    HStack(spacing: KM.Space.xs) {
                        Circle()
                            .fill(palette.warning)
                            .frame(width: 5, height: 5)
                        Text(extraWarning)
                            .font(KM.TypeScale.caption(.regular))
                            .foregroundStyle(palette.warning)
                    }
                    .padding(.horizontal, KM.Space.sm)
                    .padding(.vertical, KM.Space.xs)
                    .background(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .fill(palette.canvas)
                            .overlay(
                                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                    .strokeBorder(palette.warning.opacity(0.45), lineWidth: KM.Stroke.hairline)
                            )
                    )
                }
            }
        }
    }
}
