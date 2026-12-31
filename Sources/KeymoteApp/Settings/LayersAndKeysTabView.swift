import KeymoteCore
import KeymoteMac
import SwiftUI

/// De-crowded 2-column layout for 「按键与层」:
/// - Unified 52pt horizontal top Layer Bar (matching `OverviewOverlayView`'s tab bar grammar),
///   with compact `+` creation and a `层设置` popover replacing the cramped extra vertical column.
/// - Left open adaptive paper/graphite RC003 gallery (no artificial dark backdrop box).
/// - Right generous 3-gesture Key Inspector with concentric CrAnE cards.
struct LayersAndKeysTabView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let palette: KM.PopoverPalette

    var body: some View {
        VStack(spacing: 0) {
            topLayerBar
            hairlineH
            HStack(spacing: 0) {
                remoteGalleryColumn
                hairlineV
                keyInspectorColumn
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(isPresented: $viewModel.showNewLayerSheet) {
            newLayerSheet
        }
        .alert(L10n.tr("layersTab.deleteAlertTitle"), isPresented: Binding<Bool>(
            get: { viewModel.pendingDeleteLayerID != nil },
            set: { if !$0 { viewModel.pendingDeleteLayerID = nil } }
        )) {
            Button(L10n.tr("layersTab.cancel"), role: .cancel) {
                viewModel.pendingDeleteLayerID = nil
            }
            Button(L10n.tr("layersTab.deleteAndClean"), role: .destructive) {
                if let id = viewModel.pendingDeleteLayerID {
                    viewModel.mutate { $0.deleteLayer(id, cascadeCleanup: true) }
                }
                viewModel.pendingDeleteLayerID = nil
            }
        } message: {
            if let id = viewModel.pendingDeleteLayerID, let layer = viewModel.draft.keymap.layers[id] {
                if viewModel.pendingDeleteRefs.isEmpty {
                    Text(L10n.tr("layersTab.deleteConfirmNoRefs", layer.displayName, id.rawValue))
                } else {
                    Text(L10n.tr("layersTab.deleteConfirmWithRefs", layer.displayName, viewModel.pendingDeleteRefs.prefix(5).joined(separator: "\n• ")))
                }
            }
        }
    }

    private var hairlineV: some View {
        Rectangle()
            .fill(palette.line)
            .frame(width: KM.Stroke.hairline)
    }

    private var hairlineH: some View {
        Rectangle()
            .fill(palette.line)
            .frame(height: KM.Stroke.hairline)
    }

    // MARK: - Unified 52pt Current-Layer Header (Layer List Lives in Sidebar Submenu)

    private var topLayerBar: some View {
        let keymap = viewModel.draft.keymap
        let current = viewModel.currentLayer
        let roleBadge: String? = {
            guard let current else { return nil }
            if current.id == keymap.baseLayerID {
                return L10n.tr("layer.badge.base")
            }
            return keymap.onDemandRoleBadge(for: current.id)
        }()

        return HStack(spacing: KM.Space.md) {
            if let current {
                HStack(spacing: KM.Space.sm) {
                    Image(systemName: current.resolvedIcon)
                        .font(KM.TypeScale.body(.semibold))
                        .foregroundStyle(palette.inkPrimary)

                    Text(current.displayName)
                        .font(KM.TypeScale.title(.semibold))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)

                    if let roleBadge {
                        Text(roleBadge)
                            .font(KM.TypeScale.micro(.medium, mono: true))
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.horizontal, KM.Space.xs)
                            .padding(.vertical, KM.Space.xxxs)
                            .background(
                                RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                    .fill(palette.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                            .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                                    )
                            )
                    }

                    Text(current.id.rawValue)
                        .font(KM.TypeScale.caption(.regular, mono: true))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: KM.Space.xs)

            if let current {
                Button(L10n.tr("layersTab.layerSettings")) {
                    viewModel.focusIconCategory(for: current.resolvedIcon, fallback: .workspace)
                    viewModel.showLayerSettingsPopover.toggle()
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .fixedSize()
                .popover(isPresented: $viewModel.showLayerSettingsPopover, arrowEdge: .bottom) {
                    layerSettingsPopover(current)
                }
            }

            Button(L10n.tr("layersTab.newLayer")) {
                viewModel.newLayerName = ""
                viewModel.newLayerIcon = nil
                viewModel.newLayerInCycle = true
                viewModel.selectedIconCategory = .workspace
                viewModel.showNewLayerSheet = true
            }
            .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
            .fixedSize()
        }
        .padding(.horizontal, KM.Space.xl)
        .frame(height: KM.Layout.settingsHeaderHeight)
    }

    private func layerSettingsPopover(_ layer: Layer) -> some View {
        let keymap = viewModel.draft.keymap
        let isBase = (layer.id == keymap.baseLayerID)
        let cycleIDs = keymap.cycleLayerIDs
        let cycleIndex = cycleIDs.firstIndex(of: layer.id)
        let inCycle = (cycleIndex != nil)

        return VStack(alignment: .leading, spacing: KM.Space.md) {
            HStack {
                Text(L10n.tr("layersTab.popover.title"))
                    .font(KM.TypeScale.body(.semibold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Text(layer.id.rawValue)
                    .font(KM.TypeScale.micro(.regular, mono: true))
                    .foregroundStyle(palette.inkMuted)
            }

            KMFormRow(label: L10n.tr("layersTab.popover.displayName"), palette: palette, labelWidth: 64) {
                KMTextField(
                    placeholder: L10n.tr("layersTab.popover.namePlaceholder"),
                    text: Binding<String>(
                        get: { viewModel.draft.keymap.layers[layer.id]?.displayName ?? "" },
                        set: { nextName in
                            viewModel.mutate(coalesceKey: "layer.name.\(layer.id.rawValue)") { profile in
                                if let localizedDefault = DefaultKeymap.localizedDefaultLayerName(for: layer.id),
                                   let canonical = DefaultKeymap.canonicalLayerName(for: layer.id),
                                   nextName == localizedDefault {
                                    profile.keymap.layers[layer.id]?.name = canonical
                                } else {
                                    profile.keymap.layers[layer.id]?.name = nextName
                                }
                            }
                        }
                    ),
                    palette: palette
                )
            }

            VStack(alignment: .leading, spacing: KM.Space.xs) {
                Text(L10n.tr("layersTab.popover.icon"))
                    .font(KM.TypeScale.caption(.medium))
                    .foregroundStyle(palette.inkSecondary)

                KMIconPickerGrid(
                    selectedIcon: viewModel.draft.keymap.layers[layer.id]?.icon,
                    resolvedIcon: viewModel.draft.keymap.layers[layer.id]?.resolvedIcon ?? layer.resolvedIcon,
                    resetLabel: L10n.tr("iconPicker.resetDefault"),
                    category: $viewModel.selectedIconCategory,
                    palette: palette
                ) { nextIcon in
                    let normalized = KeymoteIconCatalog.normalizedCustomIcon(
                        nextIcon,
                        defaultIcon: KeymoteIconCatalog.defaultLayerIcon(for: layer.id)
                    )
                    viewModel.mutate(coalesceKey: "layer.icon.\(layer.id.rawValue)") { profile in
                        profile.keymap.layers[layer.id]?.icon = normalized
                    }
                }
            }

            KMCheckboxRow(
                title: L10n.tr("layersTab.popover.inCycle"),
                isOn: Binding<Bool>(
                    get: { inCycle },
                    set: { enable in
                        viewModel.mutate { profile in
                            if enable {
                                if !profile.keymap.layerOrder.contains(layer.id) {
                                    profile.keymap.layerOrder.append(layer.id)
                                }
                            } else if profile.keymap.layerOrder.count > 1 {
                                profile.keymap.layerOrder.removeAll { $0 == layer.id }
                            }
                        }
                    }
                ),
                palette: palette,
                disabled: inCycle && keymap.layerOrder.count <= 1
            )

            if let idx = cycleIndex, cycleIDs.count > 1 {
                HStack(spacing: KM.Space.xs) {
                    Text(L10n.tr("layersTab.popover.cycleOrder"))
                        .font(KM.TypeScale.caption(.medium))
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    Button(L10n.tr("layersTab.popover.moveLeft")) {
                        moveCycleLayer(at: idx, delta: -1)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .disabled(idx == 0)

                    Button(L10n.tr("layersTab.popover.moveRight")) {
                        moveCycleLayer(at: idx, delta: 1)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .disabled(idx + 1 >= cycleIDs.count)
                }
            }

            hairlineH

            HStack(spacing: KM.Space.xs) {
                if !isBase {
                    Button(L10n.tr("layersTab.popover.setBase")) {
                        viewModel.mutate { $0.keymap.baseLayerID = layer.id }
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                }

                Button(L10n.tr("layersTab.popover.duplicate")) {
                    viewModel.showLayerSettingsPopover = false
                    duplicateLayer(layer)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                Spacer(minLength: 0)

                if !isBase {
                    Button(L10n.tr("layersTab.popover.delete")) {
                        viewModel.showLayerSettingsPopover = false
                        viewModel.pendingDeleteRefs = viewModel.draft.referencesToLayer(layer.id)
                        viewModel.pendingDeleteLayerID = layer.id
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                }
            }
        }
        .padding(KM.Space.lg)
        .frame(width: 344)
        .background(palette.canvas)
    }

    // MARK: - Left Column: Open Paper/Graphite RC003 Gallery (No Dark Brick)

    private var remoteGalleryColumn: some View {
        let boundKeys = Set(viewModel.currentLayer?.bindings.filter { !$0.value.isEmpty }.keys.map { $0 } ?? [])

        return VStack(spacing: 0) {
            // Quiet floating top control strip on the open canvas
            HStack(spacing: KM.Space.xs) {
                Circle()
                    .fill(viewModel.isRemotePickEnabled ? palette.inkPrimary : palette.inkMuted)
                    .frame(width: KM.Layout.settingsStatusDotSize, height: KM.Layout.settingsStatusDotSize)

                Text(viewModel.isRemotePickEnabled ? L10n.tr("layersTab.remotePickOn") : L10n.tr("layersTab.remotePickOff"))
                    .font(KM.TypeScale.caption(.medium))
                    .foregroundStyle(palette.inkSecondary)

                Spacer(minLength: 0)

                KMToggleSwitch(
                    isOn: Binding<Bool>(
                        get: { viewModel.isRemotePickEnabled },
                        set: { viewModel.setRemotePickEnabled($0) }
                    ),
                    palette: palette
                )
            }
            .padding(.horizontal, KM.Space.lg)
            .padding(.top, KM.Space.lg)
            .help(L10n.tr("layersTab.remotePickHelp"))

            // Open adaptive studio canvas (no dark rectangle backdrop)
            GeometryReader { geo in
                let verticalBudget = max(200, geo.size.height - KM.Space.xl * 2)
                let horizontalBudget = max(84, geo.size.width - KM.Space.xl * 2)
                let remoteWidth = min(132, verticalBudget / RC003Geometry.aspectRatio, horizontalBudget)

                RC003RemoteView(
                    width: remoteWidth,
                    pressedKey: viewModel.livePressedRemoteKey,
                    boundKeys: boundKeys,
                    selectedKey: viewModel.selectedKeyID,
                    surfaceStyle: .adaptiveSurface,
                    onSelectKey: { key in
                        viewModel.selectedKeyID = key
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Quiet bottom status caption
            Text(L10n.tr("layersTab.boundSummary", boundKeys.count))
                .font(KM.TypeScale.micro(.regular, mono: true))
                .foregroundStyle(palette.inkMuted)
                .padding(.bottom, KM.Space.lg)
        }
        .frame(width: KM.Layout.settingsRemoteStageWidth)
        .background(palette.canvas)
    }

    // MARK: - Right Column: Generous 3-Gesture Key Inspector

    private var keyInspectorColumn: some View {
        let layerID = viewModel.selectedLayerID
        let keyID = viewModel.selectedKeyID
        let behavior = viewModel.currentLayer?.bindings[keyID] ?? KeyBehavior()
        let availableLayers = viewModel.draft.keymap.allOrderedLayerIDs.compactMap { viewModel.draft.keymap.layers[$0] }
        let otherLayers = availableLayers.filter { $0.id != layerID }
        let builtinDefaultBehavior = KeymoteProfile.builtinDefault().keymap.layers[layerID]?.bindings[keyID]
        let canRestoreBuiltin = KeymoteProfile.builtinDefault().keymap.layers[layerID] != nil && behavior != (builtinDefaultBehavior ?? KeyBehavior())

        return KMScrollView(palette: palette) {
            VStack(alignment: .leading, spacing: KM.Space.lg) {
                // Airy inspector title row + inline 1KRO latency readout
                VStack(alignment: .leading, spacing: KM.Space.xs) {
                    HStack(spacing: KM.Space.sm) {
                        RC003KeyIcon(key: keyID, size: 15)
                            .foregroundStyle(palette.inkPrimary)
                            .frame(width: KM.Layout.settingsIconButtonSize, height: KM.Layout.settingsIconButtonSize)
                            .background(
                                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                    .fill(palette.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                            .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                                    )
                            )

                        Text(keyID.localizedFullName)
                            .font(KM.TypeScale.title(.semibold))
                            .foregroundStyle(palette.inkPrimary)
                            .fixedSize(horizontal: true, vertical: false)

                        Text(keyID.rawValue)
                            .font(KM.TypeScale.caption(.regular, mono: true))
                            .foregroundStyle(palette.inkMuted)
                            .fixedSize(horizontal: true, vertical: false)

                        Spacer(minLength: KM.Space.sm)

                        if !otherLayers.isEmpty {
                            Menu {
                                Button(L10n.tr("layersTab.copyToAllOthers", otherLayers.count)) {
                                    viewModel.mutate { profile in
                                        profile.copyKeyBehavior(from: layerID, key: keyID, to: otherLayers.map(\.id))
                                    }
                                }
                                Divider()
                                ForEach(otherLayers) { target in
                                    Button(L10n.tr("layersTab.copyToOne", target.displayName)) {
                                        viewModel.mutate { profile in
                                            profile.copyKeyBehavior(from: layerID, key: keyID, to: [target.id])
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: KM.Space.xxs) {
                                    Text(L10n.tr("layersTab.copyToOtherLayers"))
                                    Image(systemName: "chevron.down")
                                        .font(KM.TypeScale.micro(.semibold))
                                }
                                .font(KM.TypeScale.caption(.medium))
                                .foregroundStyle(palette.inkPrimary)
                                .padding(.horizontal, KM.Space.sm)
                                .frame(height: KM.Layout.compactControlHeight)
                                .background(
                                    RoundedRectangle(cornerRadius: KM.Layout.actionRowInnerRadius, style: .continuous)
                                        .fill(palette.surfaceRaised)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: KM.Layout.actionRowInnerRadius, style: .continuous)
                                                .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                                        )
                                )
                            }
                            .menuStyle(.button)
                            .buttonStyle(.plain)
                            .menuIndicator(.hidden)
                            .fixedSize()
                        }

                        if canRestoreBuiltin {
                            Button(L10n.tr("layersTab.restoreDefault")) {
                                updateBehavior { b in
                                    b = builtinDefaultBehavior ?? KeyBehavior()
                                }
                            }
                            .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                            .fixedSize()
                        }

                        if !behavior.isEmpty {
                            Button(L10n.tr("layersTab.clear")) {
                                updateBehavior { $0 = KeyBehavior() }
                            }
                            .buttonStyle(KMMonochromeButtonStyle(palette: palette, muted: true, compact: true))
                            .fixedSize()
                        }
                    }

                    // 1KRO disambiguation latency insight (clean single line, ample width)
                    Text(behavior.latencySummary(globalTiming: viewModel.draft.keymap.timing))
                        .font(KM.TypeScale.caption(.regular, mono: true))
                        .foregroundStyle(palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // 1. Tap Gesture
                gestureCard(
                    title: L10n.tr("layersTab.gesture.tap"),
                    codeTag: "Tap",
                    subtitle: behavior.tap?.defaultHUDLabel ?? L10n.tr("layersTab.unbound"),
                    isEnabled: Binding<Bool>(
                        get: { behavior.tap != nil },
                        set: { on in
                            updateBehavior { $0.tap = on ? .keyChord(KeyChord(key: .space)) : nil }
                        }
                    )
                ) {
                    if let tapAction = behavior.tap {
                        ActionEditorView(
                            action: Binding(
                                get: { tapAction },
                                set: { next in updateBehavior { $0.tap = next } }
                            ),
                            availableLayers: availableLayers,
                            availableAudioInputs: viewModel.snapshot.voice.physicalInputs,
                            palette: palette,
                            allowExternalCommands: viewModel.snapshot.config.allowExternalCommands,
                            toolNameProvider: { viewModel.draft.displayName(for: $0) },
                            onEnableExternalCommands: { viewModel.appViewModel.setAllowExternalCommands(true) },
                            onRecordingStateChanged: { viewModel.setShortcutRecordingActive($0) }
                        )
                    }
                }

                // 2. Double-Tap Gesture
                gestureCard(
                    title: L10n.tr("layersTab.gesture.doubleTap"),
                    codeTag: "Double-Tap",
                    subtitle: behavior.doubleTap?.defaultHUDLabel ?? L10n.tr("layersTab.unbound"),
                    isEnabled: Binding<Bool>(
                        get: { behavior.doubleTap != nil },
                        set: { on in
                            updateBehavior { $0.doubleTap = on ? .keyChord(KeyChord(key: .return)) : nil }
                        }
                    )
                ) {
                    if let dtAction = behavior.doubleTap {
                        ActionEditorView(
                            action: Binding(
                                get: { dtAction },
                                set: { next in updateBehavior { $0.doubleTap = next } }
                            ),
                            availableLayers: availableLayers,
                            availableAudioInputs: viewModel.snapshot.voice.physicalInputs,
                            palette: palette,
                            allowExternalCommands: viewModel.snapshot.config.allowExternalCommands,
                            toolNameProvider: { viewModel.draft.displayName(for: $0) },
                            onEnableExternalCommands: { viewModel.appViewModel.setAllowExternalCommands(true) },
                            onRecordingStateChanged: { viewModel.setShortcutRecordingActive($0) }
                        )
                    }
                }

                // 3. Hold Gesture
                gestureCard(
                    title: L10n.tr("layersTab.gesture.hold"),
                    codeTag: "Hold",
                    subtitle: behavior.hold?.defaultHUDLabel ?? L10n.tr("layersTab.unbound"),
                    isEnabled: Binding<Bool>(
                        get: { behavior.hold != nil },
                        set: { on in
                            updateBehavior { $0.hold = on ? .trigger(.openTool(.gridPointer)) : nil }
                        }
                    )
                ) {
                    if let holdAction = behavior.hold {
                        HoldActionEditorView(
                            hold: Binding(
                                get: { holdAction },
                                set: { next in updateBehavior { $0.hold = next } }
                            ),
                            defaultMotion: viewModel.draft.motion,
                            availableLayers: availableLayers,
                            availableAudioInputs: viewModel.snapshot.voice.physicalInputs,
                            palette: palette,
                            allowExternalCommands: viewModel.snapshot.config.allowExternalCommands,
                            toolNameProvider: { viewModel.draft.displayName(for: $0) },
                            onEnableExternalCommands: { viewModel.appViewModel.setAllowExternalCommands(true) },
                            onRecordingStateChanged: { viewModel.setShortcutRecordingActive($0) }
                        )
                    }
                }

                // 4. Per-key label & timing override card
                KMSectionCard(
                    title: L10n.tr("layersTab.tuning.title"),
                    badge: L10n.tr("layersTab.tuning.optional"),
                    palette: palette
                ) {
                    VStack(alignment: .leading, spacing: KM.Space.sm) {
                        KMFormRow(label: L10n.tr("layersTab.tuning.shortLabel"), palette: palette) {
                            KMTextField(
                                placeholder: L10n.tr("layersTab.tuning.shortLabelPlaceholder"),
                                text: Binding<String>(
                                    get: { behavior.hudLabel ?? "" },
                                    set: { raw in
                                        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                                        updateBehavior(coalesceKey: "key.label.\(layerID.rawValue).\(keyID.rawValue)") {
                                            $0.hudLabel = trimmed.isEmpty ? nil : raw
                                        }
                                    }
                                ),
                                palette: palette
                            )
                        }

                        HStack(spacing: KM.Space.md) {
                            KMCheckboxRow(
                                title: L10n.tr("layersTab.tuning.holdThreshold"),
                                isOn: Binding<Bool>(
                                    get: { behavior.timing?.holdMs != nil },
                                    set: { enabled in
                                        updateBehavior { b in
                                            var t = b.timing ?? TimingOverride()
                                            t.holdMs = enabled ? viewModel.draft.keymap.timing.holdMs : nil
                                            b.timing = (t.holdMs == nil && t.doubleTapWindowMs == nil) ? nil : t
                                        }
                                    }
                                ),
                                palette: palette
                            )
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(minWidth: 148, alignment: .leading)

                            if let hMs = behavior.timing?.holdMs {
                                KMStepperPill(
                                    value: Binding<Int>(
                                        get: { hMs },
                                        set: { val in
                                            updateBehavior(coalesceKey: "key.holdMs.\(layerID.rawValue).\(keyID.rawValue)") { b in
                                                var t = b.timing ?? TimingOverride()
                                                t.holdMs = val
                                                b.timing = t
                                            }
                                        }
                                    ),
                                    range: 50...2000,
                                    step: 10,
                                    unit: "ms",
                                    palette: palette
                                )
                            }

                            Spacer(minLength: 0)
                        }

                        HStack(spacing: KM.Space.md) {
                            KMCheckboxRow(
                                title: L10n.tr("layersTab.tuning.doubleTapWindow"),
                                isOn: Binding<Bool>(
                                    get: { behavior.timing?.doubleTapWindowMs != nil },
                                    set: { enabled in
                                        updateBehavior { b in
                                            var t = b.timing ?? TimingOverride()
                                            t.doubleTapWindowMs = enabled ? viewModel.draft.keymap.timing.doubleTapWindowMs : nil
                                            b.timing = (t.holdMs == nil && t.doubleTapWindowMs == nil) ? nil : t
                                        }
                                    }
                                ),
                                palette: palette
                            )
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(minWidth: 148, alignment: .leading)

                            if let dtMs = behavior.timing?.doubleTapWindowMs {
                                KMStepperPill(
                                    value: Binding<Int>(
                                        get: { dtMs },
                                        set: { val in
                                            updateBehavior(coalesceKey: "key.dtMs.\(layerID.rawValue).\(keyID.rawValue)") { b in
                                                var t = b.timing ?? TimingOverride()
                                                t.doubleTapWindowMs = val
                                                b.timing = t
                                            }
                                        }
                                    ),
                                    range: 50...1000,
                                    step: 10,
                                    unit: "ms",
                                    palette: palette
                                )
                            }

                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            .padding(.horizontal, KM.Space.xl)
            .padding(.vertical, KM.Space.lg)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func gestureCard<Content: View>(
        title: String,
        codeTag: String,
        subtitle: String,
        isEnabled: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: KM.Space.md) {
            HStack(spacing: KM.Space.sm) {
                HStack(spacing: KM.Space.xs) {
                    Text(title)
                        .font(KM.TypeScale.body(.semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Text(codeTag)
                        .font(KM.TypeScale.micro(.regular, mono: true))
                        .foregroundStyle(palette.inkMuted)
                }

                Spacer(minLength: KM.Space.xs)

                Text(subtitle)
                    .font(KM.TypeScale.caption(.medium, mono: true))
                    .foregroundStyle(isEnabled.wrappedValue ? palette.inkSecondary : palette.inkMuted)
                    .lineLimit(1)

                KMToggleSwitch(isOn: isEnabled, palette: palette)
            }

            if isEnabled.wrappedValue {
                hairlineH
                content()
            }
        }
        .padding(KM.Layout.settingsCardInset)
        .background(
            RoundedRectangle(cornerRadius: KM.Layout.settingsCardOuterRadius, style: .continuous)
                .fill(palette.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Layout.settingsCardOuterRadius, style: .continuous)
                        .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                )
        )
    }

    // MARK: - New Layer Sheet

    private var newLayerSheet: some View {
        VStack(alignment: .leading, spacing: KM.Space.md) {
            Text(L10n.tr("layersTab.sheet.title"))
                .font(KM.TypeScale.title(.semibold))
                .foregroundStyle(palette.inkPrimary)

            KMTextField(placeholder: L10n.tr("layersTab.sheet.placeholder"), text: $viewModel.newLayerName, palette: palette)

            VStack(alignment: .leading, spacing: KM.Space.xs) {
                Text(L10n.tr("layersTab.sheet.icon"))
                    .font(KM.TypeScale.caption(.medium))
                    .foregroundStyle(palette.inkSecondary)

                KMIconPickerGrid(
                    selectedIcon: viewModel.newLayerIcon,
                    resolvedIcon: viewModel.newLayerIcon ?? KeymoteIconCatalog.Chrome.layerStackFallback,
                    resetLabel: L10n.tr("iconPicker.resetDefault"),
                    category: $viewModel.selectedIconCategory,
                    palette: palette
                ) { nextIcon in
                    viewModel.newLayerIcon = KeymoteIconCatalog.normalizedCustomIcon(
                        nextIcon,
                        defaultIcon: KeymoteIconCatalog.Chrome.layerStackFallback
                    )
                }
            }

            KMCheckboxRow(
                title: L10n.tr("layersTab.sheet.inCycle"),
                isOn: $viewModel.newLayerInCycle,
                palette: palette,
                font: KM.TypeScale.label(.regular)
            )

            Text(L10n.tr("layersTab.sheet.note"))
                .font(KM.TypeScale.caption(.regular))
                .foregroundStyle(palette.inkSecondary)

            HStack {
                Spacer()
                Button(L10n.tr("layersTab.cancel")) { viewModel.showNewLayerSheet = false }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette))
                Button(L10n.tr("layersTab.sheet.create")) {
                    let trimmed = viewModel.newLayerName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let displayName = trimmed.isEmpty ? L10n.tr("layer.newDefaultName") : trimmed
                    let newID = viewModel.draft.nextAvailableLayerID(suggestedName: displayName)
                    let baseVoice = viewModel.draft.keymap.baseLayer.bindings[.voice] ?? DefaultKeymap.voiceBehavior
                    let newLayer = Layer(
                        id: newID,
                        name: displayName,
                        icon: KeymoteIconCatalog.normalizedCustomIcon(
                            viewModel.newLayerIcon,
                            defaultIcon: KeymoteIconCatalog.defaultLayerIcon(for: newID)
                        ),
                        bindings: [
                            .power: DefaultKeymap.powerCycleBehavior,
                            .voice: baseVoice,
                            .tv: DefaultKeymap.tvToolAnchorBehavior,
                        ]
                    )
                    let addToCycle = viewModel.newLayerInCycle
                    viewModel.mutate { profile in
                        profile.keymap.layers[newID] = newLayer
                        if addToCycle {
                            profile.keymap.layerOrder.append(newID)
                        }
                    }
                    viewModel.selectedLayerID = newID
                    viewModel.showNewLayerSheet = false
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, prominent: true))
            }
        }
        .padding(KM.Space.lg)
        .frame(width: 380)
        .background(palette.canvas)
    }

    // MARK: - Helpers

    private func updateBehavior(coalesceKey: String? = nil, _ transform: (inout KeyBehavior) -> Void) {
        let layerID = viewModel.selectedLayerID
        let keyID = viewModel.selectedKeyID
        viewModel.mutate(coalesceKey: coalesceKey) { profile in
            guard var layer = profile.keymap.layers[layerID] else { return }
            var current = layer.bindings[keyID] ?? KeyBehavior()
            transform(&current)
            if current.isEmpty {
                layer.bindings.removeValue(forKey: keyID)
            } else {
                layer.bindings[keyID] = current
            }
            profile.keymap.layers[layerID] = layer
        }
    }

    private func moveCycleLayer(at index: Int, delta: Int) {
        let target = index + delta
        viewModel.mutate { profile in
            var order = profile.keymap.cycleLayerIDs
            guard index >= 0, index < order.count, target >= 0, target < order.count else { return }
            order.swapAt(index, target)
            profile.keymap.layerOrder = order
        }
    }

    private func duplicateLayer(_ source: Layer) {
        let copyName = L10n.tr("layer.copySuffix", source.displayName)
        let newID = viewModel.draft.nextAvailableLayerID(suggestedName: source.id.rawValue + "_copy")
        let copy = Layer(id: newID, name: copyName, icon: source.icon, accentHex: source.accentHex, bindings: source.bindings)
        viewModel.mutate { profile in
            profile.keymap.layers[newID] = copy
            if profile.keymap.layerOrder.contains(source.id) {
                profile.keymap.layerOrder.append(newID)
            }
        }
        viewModel.selectedLayerID = newID
    }
}
