import KeymoteCore
import KeymoteMac
import SwiftUI

struct SettingsRootView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var palette: KM.PopoverPalette {
        KM.PopoverPalette.forScheme(colorScheme)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle()
                .fill(palette.line)
                .frame(width: KM.Stroke.hairline)
            mainContent
        }
        .background(palette.canvas)
        .tint(palette.activeFill)
        .ignoresSafeArea(.container, edges: .top)
        .environment(\.locale, viewModel.appViewModel.resolvedLanguage.locale)
        .onChange(of: viewModel.selectedTab) { _, _ in
            viewModel.syncKeyCaptureHandler()
        }
    }

    // MARK: - Left Sidebar

    private var sidebar: some View {
        let snap = viewModel.snapshot
        let hasConfigIssues = !viewModel.validationErrors.isEmpty || !viewModel.validationWarnings.isEmpty || snap.config.hasLoadErrors

        return VStack(alignment: .leading, spacing: 0) {
            // Traffic-light clearance + brand identity & monochrome hardware status
            sidebarBrandHeader(snap)

            // Scrollable grouped navigation tree (prevents overflow when user creates many custom layers)
            KMScrollView(palette: palette) {
                VStack(alignment: .leading, spacing: KM.Space.md) {
                    // Group 1: Mapping & Tools
                    sidebarGroup(L10n.tr("settings.group.mapping")) {
                        layersTreeSection
                        toolsTreeSection
                        sidebarLeafRow(
                            tab: .appRules,
                            countBadge: viewModel.draft.keymap.appRules.isEmpty ? nil : "\(viewModel.draft.keymap.appRules.count)"
                        )
                    }

                    // Group 2: Input & Voice
                    sidebarGroup(L10n.tr("settings.group.input")) {
                        sidebarLeafRow(tab: .inputAndTiming)
                        sidebarLeafRow(tab: .voice)
                    }

                    // Group 3: General & Config
                    sidebarGroup(L10n.tr("settings.group.system")) {
                        sidebarLeafRow(
                            tab: .generalAndAppearance,
                            countBadge: viewModel.appViewModel.updatePhase.availableUpdate != nil ? "●" : nil
                        )
                        sidebarLeafRow(tab: .configAndSecurity, warningDot: hasConfigIssues)
                    }
                }
                .padding(.horizontal, KM.Space.sm)
                .padding(.bottom, KM.Space.md)
            }

            Rectangle()
                .fill(palette.line)
                .frame(height: KM.Stroke.hairline)
                .padding(.horizontal, KM.Space.md)

            // Auto-save status & Undo/Redo strip
            VStack(alignment: .leading, spacing: KM.Space.sm) {
                HStack(spacing: KM.Space.xs) {
                    Circle()
                        .fill(viewModel.autoSaveStatus.isWarning ? palette.warning : palette.inkPrimary.opacity(0.60))
                        .frame(width: KM.Layout.settingsStatusDotSize, height: KM.Layout.settingsStatusDotSize)
                    Text(viewModel.autoSaveStatus.label)
                        .font(KM.TypeScale.caption(.regular, mono: true))
                        .foregroundStyle(viewModel.autoSaveStatus.isWarning ? palette.warning : palette.inkSecondary)
                        .lineLimit(2)
                }

                HStack(spacing: KM.Space.xs) {
                    Button {
                        viewModel.undo()
                    } label: {
                        HStack(spacing: KM.Space.xxs) {
                            Image(systemName: "arrow.uturn.backward")
                                .font(KM.TypeScale.caption(.medium))
                            Text(L10n.tr("settings.undo"))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .disabled(!viewModel.canUndo)
                    .opacity(viewModel.canUndo ? 1.0 : 0.45)
                    .help(L10n.tr("settings.undoHelp"))

                    Button {
                        viewModel.redo()
                    } label: {
                        HStack(spacing: KM.Space.xxs) {
                            Image(systemName: "arrow.uturn.forward")
                                .font(KM.TypeScale.caption(.medium))
                            Text(L10n.tr("settings.redo"))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .disabled(!viewModel.canRedo)
                    .opacity(viewModel.canRedo ? 1.0 : 0.45)
                    .help(L10n.tr("settings.redoHelp"))
                }
            }
            .padding(KM.Space.md)
        }
        .frame(width: KM.Layout.settingsSidebarWidth)
        .background(palette.surface)
    }

    private func sidebarBrandHeader(_ snap: RuntimeStateSnapshot) -> some View {
        let connected = snap.device != nil
        let battery = snap.voice.battery
        let isPowered = (battery.powerState == .charging || battery.powerState == .externalPowerNotCharging)

        return HStack(alignment: .center, spacing: KM.Space.xs) {
            KeymoteAppIconView(size: 50)

            VStack(alignment: .leading, spacing: KM.Space.xxxs) {
                Text("Keymote")
                    .font(KM.TypeScale.title(.semibold))
                    .tracking(-0.2)
                    .foregroundStyle(palette.inkPrimary)

                HStack(spacing: KM.Space.xxs) {
                    Circle()
                        .fill(connected ? palette.inkPrimary : Color.clear)
                        .overlay(
                            Circle()
                                .strokeBorder(connected ? palette.inkPrimary : palette.lineStrong, lineWidth: KM.Stroke.regular)
                        )
                        .frame(width: 5, height: 5)

                    Text(snap.device?.modelNumber ?? L10n.tr("settings.sidebar.disconnected"))
                        .font(KM.TypeScale.micro(.regular, mono: true))
                        .foregroundStyle(palette.inkSecondary)
                        .lineLimit(1)

                    if let level = battery.levelPercent {
                        Text("·")
                            .font(KM.TypeScale.micro(.regular, mono: true))
                            .foregroundStyle(palette.inkMuted)
                        Text("\(level)%")
                            .font(KM.TypeScale.micro(.regular, mono: true))
                            .foregroundStyle(palette.inkSecondary)
                            .lineLimit(1)
                        if isPowered {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(palette.inkSecondary)
                        }
                    } else if isPowered {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(palette.inkSecondary)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 36)
        .padding(.bottom, KM.Space.md)
        .padding(.leading, KM.Space.xs)
        .padding(.trailing, KM.Space.sm)
    }

    private func sidebarGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: KM.Space.xxxs) {
            Text(title)
                .font(KM.TypeScale.micro(.semibold))
                .tracking(0.5)
                .foregroundStyle(palette.inkMuted)
                .padding(.horizontal, KM.Space.sm)
                .padding(.bottom, KM.Space.xxxs)

            content()
        }
    }

    // MARK: - Expandable Layers Section

    private var layersTreeSection: some View {
        let keymap = viewModel.draft.keymap
        let cycleIDs = keymap.cycleLayerIDs
        let onDemandIDs = keymap.allOrderedLayerIDs.filter { !cycleIDs.contains($0) }
        let isActiveTab = (viewModel.selectedTab == .layersAndKeys)
        let expanded = viewModel.isLayersSectionExpanded
        let highlightParent = isActiveTab && !expanded

        return VStack(alignment: .leading, spacing: KM.Space.xxxs) {
            sidebarParentRow(
                title: SettingsTab.layersAndKeys.title,
                isExpanded: expanded,
                isActiveTab: isActiveTab,
                highlightFill: highlightParent,
                icon: {
                    KeymoteMarkIcon(size: 15.5, outline: true)
                        .foregroundStyle(highlightParent ? palette.activeInk : (isActiveTab ? palette.inkPrimary : palette.inkSecondary))
                },
                onPrimaryTap: {
                    if isActiveTab {
                        viewModel.isLayersSectionExpanded.toggle()
                    } else {
                        viewModel.selectedTab = .layersAndKeys
                        viewModel.isLayersSectionExpanded = true
                    }
                },
                onToggleExpand: {
                    viewModel.isLayersSectionExpanded.toggle()
                }
            )

            if expanded {
                VStack(alignment: .leading, spacing: KM.Space.xxxs) {
                    ForEach(cycleIDs, id: \.self) { layerID in
                        if let layer = keymap.layers[layerID] {
                            sidebarLayerSubRow(
                                layer: layer,
                                badge: layerID == keymap.baseLayerID ? L10n.tr("layer.badge.base") : nil
                            )
                        }
                    }

                    if !onDemandIDs.isEmpty {
                        Rectangle()
                            .fill(palette.line)
                            .frame(height: KM.Stroke.hairline)
                            .padding(.leading, 28)
                            .padding(.trailing, KM.Space.sm)
                            .padding(.vertical, KM.Space.xxxs)

                        ForEach(onDemandIDs, id: \.self) { layerID in
                            if let layer = keymap.layers[layerID] {
                                sidebarLayerSubRow(
                                    layer: layer,
                                    badge: keymap.onDemandRoleBadge(for: layerID)
                                )
                            }
                        }
                    }

                    Button {
                        viewModel.selectedTab = .layersAndKeys
                        viewModel.newLayerName = ""
                        viewModel.newLayerIcon = nil
                        viewModel.newLayerInCycle = true
                        viewModel.selectedIconCategory = .workspace
                        viewModel.showNewLayerSheet = true
                    } label: {
                        HStack(spacing: KM.Space.xs) {
                            Image(systemName: "plus")
                                .font(KM.TypeScale.micro(.semibold))
                                .frame(width: 14)
                                .foregroundStyle(palette.inkMuted)
                            Text(L10n.tr("settings.sidebar.addLayer"))
                                .font(KM.TypeScale.caption(.medium))
                                .foregroundStyle(palette.inkMuted)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 26)
                        .padding(.trailing, KM.Space.sm)
                        .padding(.vertical, KM.Space.xxs)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func sidebarLayerSubRow(layer: Layer, badge: String?) -> some View {
        let selected = (viewModel.selectedTab == .layersAndKeys && viewModel.selectedLayerID == layer.id)

        return Button {
            viewModel.selectedTab = .layersAndKeys
            viewModel.selectedLayerID = layer.id
        } label: {
            HStack(spacing: KM.Space.xs) {
                Image(systemName: layer.resolvedIcon)
                    .font(KM.TypeScale.caption(.medium))
                    .frame(width: 14)
                    .foregroundStyle(selected ? palette.activeInk : palette.inkSecondary)

                Text(layer.displayName)
                    .font(KM.TypeScale.label(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? palette.activeInk : palette.inkPrimary)
                    .lineLimit(1)

                Spacer(minLength: 0)

                if let badge {
                    Text(badge)
                        .font(KM.TypeScale.micro(.medium, mono: true))
                        .foregroundStyle(selected ? palette.activeInk.opacity(0.72) : palette.inkMuted)
                }
            }
            .padding(.leading, 26)
            .padding(.trailing, KM.Space.sm)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                    .fill(selected ? palette.activeFill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(L10n.tr("layersTab.ctx.edit")) {
                viewModel.selectedTab = .layersAndKeys
                viewModel.selectedLayerID = layer.id
                viewModel.focusIconCategory(for: layer.resolvedIcon, fallback: .workspace)
                viewModel.showLayerSettingsPopover = true
            }
            Button(L10n.tr("layersTab.ctx.duplicate")) {
                duplicateLayerFromSidebar(layer)
            }
            if layer.id != viewModel.draft.keymap.baseLayerID {
                Button(L10n.tr("layersTab.ctx.setBase")) {
                    viewModel.mutate { $0.keymap.baseLayerID = layer.id }
                }
                Divider()
                Button(L10n.tr("layersTab.ctx.delete"), role: .destructive) {
                    viewModel.selectedTab = .layersAndKeys
                    viewModel.pendingDeleteRefs = viewModel.draft.referencesToLayer(layer.id)
                    viewModel.pendingDeleteLayerID = layer.id
                }
            }
        }
    }

    private func duplicateLayerFromSidebar(_ source: Layer) {
        let copyName = L10n.tr("layer.copySuffix", source.displayName)
        let newID = viewModel.draft.nextAvailableLayerID(suggestedName: source.id.rawValue + "_copy")
        let copy = Layer(id: newID, name: copyName, icon: source.icon, bindings: source.bindings)
        viewModel.mutate { profile in
            profile.keymap.layers[newID] = copy
            if profile.keymap.layerOrder.contains(source.id) {
                profile.keymap.layerOrder.append(newID)
            }
        }
        viewModel.selectedTab = .layersAndKeys
        viewModel.selectedLayerID = newID
    }

    // MARK: - Expandable Tools Section

    private var toolsTreeSection: some View {
        let isActiveTab = (viewModel.selectedTab == .tools)
        let expanded = viewModel.isToolsSectionExpanded
        let highlightParent = isActiveTab && !expanded

        return VStack(alignment: .leading, spacing: KM.Space.xxxs) {
            sidebarParentRow(
                title: SettingsTab.tools.title,
                isExpanded: expanded,
                isActiveTab: isActiveTab,
                highlightFill: highlightParent,
                icon: {
                    Image(systemName: SettingsTab.tools.symbolName)
                        .font(KM.TypeScale.body(.medium))
                        .foregroundStyle(highlightParent ? palette.activeInk : (isActiveTab ? palette.inkPrimary : palette.inkSecondary))
                },
                onPrimaryTap: {
                    if isActiveTab {
                        viewModel.isToolsSectionExpanded.toggle()
                    } else {
                        viewModel.selectedTab = .tools
                        viewModel.isToolsSectionExpanded = true
                    }
                },
                onToggleExpand: {
                    viewModel.isToolsSectionExpanded.toggle()
                }
            )

            if expanded {
                VStack(alignment: .leading, spacing: KM.Space.xxxs) {
                    ForEach(ToolsSubtab.allCases) { subtab in
                        let selected = (viewModel.selectedTab == .tools && viewModel.selectedToolsSubtab == subtab)
                        let toolIcon = viewModel.draft.iconName(for: subtab.toolID)
                        let toolName = viewModel.draft.displayName(for: subtab.toolID)
                        Button {
                            viewModel.selectedTab = .tools
                            viewModel.selectedToolsSubtab = subtab
                        } label: {
                            HStack(spacing: KM.Space.xs) {
                                Image(systemName: toolIcon)
                                    .font(KM.TypeScale.caption(.medium))
                                    .frame(width: 14)
                                    .foregroundStyle(selected ? palette.activeInk : palette.inkSecondary)

                                Text(toolName)
                                    .font(KM.TypeScale.label(selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? palette.activeInk : palette.inkPrimary)
                                    .lineLimit(1)

                                Spacer(minLength: 0)
                            }
                            .padding(.leading, 26)
                            .padding(.trailing, KM.Space.sm)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                    .fill(selected ? palette.activeFill : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(L10n.tr("toolsTab.ctx.customize")) {
                                viewModel.selectedTab = .tools
                                viewModel.selectedToolsSubtab = subtab
                                viewModel.focusIconCategory(for: toolIcon, fallback: .tools)
                                viewModel.showToolIdentityPopover = true
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Shared Sidebar Row Primitives

    private func sidebarParentRow<Icon: View>(
        title: String,
        isExpanded: Bool,
        isActiveTab: Bool,
        highlightFill: Bool,
        @ViewBuilder icon: () -> Icon,
        onPrimaryTap: @escaping () -> Void,
        onToggleExpand: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 0) {
            Button(action: onPrimaryTap) {
                HStack(spacing: KM.Space.sm) {
                    icon()
                        .frame(width: KM.Space.lg)

                    Text(title)
                        .font(KM.TypeScale.body((isActiveTab || highlightFill) ? .semibold : .medium))
                        .foregroundStyle(highlightFill ? palette.activeInk : palette.inkPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onToggleExpand) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(highlightFill ? palette.activeInk.opacity(0.75) : palette.inkMuted)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, KM.Space.sm)
        .padding(.trailing, KM.Space.xxs)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                .fill(highlightFill ? palette.activeFill : Color.clear)
        )
    }

    private func sidebarLeafRow(
        tab: SettingsTab,
        countBadge: String? = nil,
        warningDot: Bool = false
    ) -> some View {
        let selected = (viewModel.selectedTab == tab)

        return Button {
            viewModel.selectedTab = tab
        } label: {
            HStack(spacing: KM.Space.sm) {
                Group {
                    if tab == .voice {
                        RC003KeyIcon(key: .voice, size: 13.5)
                    } else {
                        Image(systemName: tab.symbolName)
                            .font(KM.TypeScale.body(.medium))
                    }
                }
                .frame(width: KM.Space.lg)
                .foregroundStyle(selected ? palette.activeInk : palette.inkSecondary)

                Text(tab.title)
                    .font(KM.TypeScale.body(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? palette.activeInk : palette.inkPrimary)
                    .lineLimit(1)

                Spacer(minLength: 0)

                if warningDot {
                    Circle()
                        .fill(selected ? palette.activeInk : palette.warning)
                        .frame(width: KM.Layout.settingsStatusDotSize, height: KM.Layout.settingsStatusDotSize)
                } else if let countBadge {
                    Text(countBadge)
                        .font(KM.TypeScale.micro(.medium, mono: true))
                        .foregroundStyle(selected ? palette.activeInk.opacity(0.72) : palette.inkMuted)
                }
            }
            .padding(.horizontal, KM.Space.sm)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                    .fill(selected ? palette.activeFill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right Content & Contextual Guard Banners

    private var mainContent: some View {
        VStack(spacing: 0) {
            actionableBanners

            Group {
                switch viewModel.selectedTab {
                case .layersAndKeys:
                    LayersAndKeysTabView(viewModel: viewModel, palette: palette)
                case .tools:
                    ToolsTabView(viewModel: viewModel, palette: palette)
                case .appRules:
                    AppRulesTabView(viewModel: viewModel, palette: palette)
                case .inputAndTiming:
                    InputAndTimingTabView(viewModel: viewModel, palette: palette)
                case .voice:
                    VoiceSettingsTabView(viewModel: viewModel, palette: palette)
                case .generalAndAppearance:
                    GeneralAndAppearanceTabView(viewModel: viewModel, palette: palette)
                case .configAndSecurity:
                    ConfigAndSecurityTabView(viewModel: viewModel, palette: palette)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var actionableBanners: some View {
        VStack(spacing: 0) {
            if viewModel.autoSaveStatus == .blockedByLoadError {
                guardBanner(
                    text: L10n.tr("settings.banner.brokenDisk")
                ) {
                    Button(L10n.tr("settings.banner.fixExternally")) {
                        viewModel.appViewModel.openConfigFile()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button(L10n.tr("settings.banner.backupAndOverwrite")) {
                        viewModel.confirmOverwriteBrokenFileWithBackup()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                }
            } else if viewModel.autoSaveStatus == .awaitingBackupConsent {
                guardBanner(
                    text: L10n.tr("settings.banner.handAuthored")
                ) {
                    Button(L10n.tr("settings.banner.confirmBackupSave")) {
                        viewModel.confirmBackupAndEnableAutoSave()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, prominent: true, compact: true))
                }
            } else if viewModel.autoSaveStatus == .externalConflict {
                guardBanner(
                    text: L10n.tr("settings.banner.externalConflict")
                ) {
                    Button(L10n.tr("settings.banner.loadDisk")) {
                        viewModel.adoptExternalProfile()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button(L10n.tr("settings.banner.keepDraft")) {
                        viewModel.overwriteExternalWithDraft()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                }
            } else if let firstError = viewModel.validationErrors.first {
                guardBanner(
                    text: L10n.tr("settings.banner.validationBlocked", viewModel.validationErrors.count, firstError.formattedSummary)
                ) {
                    if viewModel.selectedTab != .configAndSecurity {
                        Button(L10n.tr("settings.banner.viewDetails")) {
                            viewModel.selectedTab = .configAndSecurity
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                    }
                }
            }
        }
    }

    private func guardBanner<Actions: View>(text: String, @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: KM.Space.sm) {
            Circle()
                .fill(palette.warning)
                .frame(width: KM.Layout.settingsStatusDotSize, height: KM.Layout.settingsStatusDotSize)

            Text(text)
                .font(KM.TypeScale.caption(.regular))
                .foregroundStyle(palette.inkPrimary)
                .lineLimit(2)

            Spacer(minLength: KM.Space.sm)

            actions()
        }
        .padding(.horizontal, KM.Space.xl)
        .padding(.vertical, KM.Space.sm)
        .background(palette.surface)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.warning.opacity(0.45))
                .frame(height: KM.Stroke.hairline)
        }
    }
}
