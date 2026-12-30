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
        .alert("删除层", isPresented: Binding<Bool>(
            get: { viewModel.pendingDeleteLayerID != nil },
            set: { if !$0 { viewModel.pendingDeleteLayerID = nil } }
        )) {
            Button("取消", role: .cancel) {
                viewModel.pendingDeleteLayerID = nil
            }
            Button("删除并清理引用", role: .destructive) {
                if let id = viewModel.pendingDeleteLayerID {
                    viewModel.mutate { $0.deleteLayer(id, cascadeCleanup: true) }
                }
                viewModel.pendingDeleteLayerID = nil
            }
        } message: {
            if let id = viewModel.pendingDeleteLayerID, let layer = viewModel.draft.keymap.layers[id] {
                if viewModel.pendingDeleteRefs.isEmpty {
                    Text("确定删除「\(layer.name)」（\(id.rawValue)）吗？删除后可通过 ⌘Z 撤销。")
                } else {
                    Text("「\(layer.name)」正被以下位置引用，删除将一并清理这些引用：\n• " + viewModel.pendingDeleteRefs.prefix(5).joined(separator: "\n• "))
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

    // MARK: - Unified 52pt Top Horizontal Layer Bar

    private var topLayerBar: some View {
        let keymap = viewModel.draft.keymap
        let cycleIDs = keymap.cycleLayerIDs
        let onDemandIDs = keymap.allOrderedLayerIDs.filter { !cycleIDs.contains($0) }

        return HStack(spacing: KM.Space.md) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: KM.Space.xxs) {
                    ForEach(cycleIDs, id: \.self) { layerID in
                        if let layer = keymap.layers[layerID] {
                            layerTabChip(
                                layer: layer,
                                badge: layerID == keymap.baseLayerID ? "底座" : nil
                            )
                        }
                    }

                    if !onDemandIDs.isEmpty {
                        Rectangle()
                            .fill(palette.lineStrong)
                            .frame(width: KM.Stroke.regular, height: 14)
                            .padding(.horizontal, KM.Space.xxs)

                        ForEach(onDemandIDs, id: \.self) { layerID in
                            if let layer = keymap.layers[layerID] {
                                layerTabChip(
                                    layer: layer,
                                    badge: keymap.onDemandRoleBadge(for: layerID)
                                )
                            }
                        }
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

            if let current = viewModel.currentLayer {
                Button("层设置") {
                    viewModel.showLayerSettingsPopover.toggle()
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .fixedSize()
                .popover(isPresented: $viewModel.showLayerSettingsPopover, arrowEdge: .bottom) {
                    layerSettingsPopover(current)
                }
            }

            Button("+ 新建层") {
                viewModel.newLayerName = ""
                viewModel.newLayerInCycle = true
                viewModel.showNewLayerSheet = true
            }
            .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
            .fixedSize()
        }
        .padding(.horizontal, KM.Space.xl)
        .frame(height: KM.Layout.settingsHeaderHeight)
    }

    private func layerTabChip(layer: Layer, badge: String?) -> some View {
        let selected = (viewModel.selectedLayerID == layer.id)

        return Button {
            viewModel.selectedLayerID = layer.id
        } label: {
            HStack(spacing: KM.Space.xxs) {
                Text(layer.name)
                    .font(KM.TypeScale.label(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? palette.activeInk : palette.inkPrimary)
                    .lineLimit(1)

                if let badge {
                    Text(badge)
                        .font(KM.TypeScale.micro(.medium, mono: true))
                        .foregroundStyle(selected ? palette.activeInk.opacity(0.72) : palette.inkMuted)
                }
            }
            .padding(.horizontal, KM.Space.md)
            .padding(.vertical, KM.Space.xs)
            .background(
                RoundedRectangle(cornerRadius: KM.Layout.tabBarInnerRadius, style: .continuous)
                    .fill(selected ? palette.activeFill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("编辑当前层…") {
                viewModel.selectedLayerID = layer.id
                viewModel.showLayerSettingsPopover = true
            }
            Button("复制层") {
                duplicateLayer(layer)
            }
            if layer.id != viewModel.draft.keymap.baseLayerID {
                Button("设为默认底座层") {
                    viewModel.mutate { $0.keymap.baseLayerID = layer.id }
                }
                Divider()
                Button("删除层…", role: .destructive) {
                    viewModel.pendingDeleteRefs = viewModel.draft.referencesToLayer(layer.id)
                    viewModel.pendingDeleteLayerID = layer.id
                }
            }
        }
    }

    private func layerSettingsPopover(_ layer: Layer) -> some View {
        let keymap = viewModel.draft.keymap
        let isBase = (layer.id == keymap.baseLayerID)
        let cycleIDs = keymap.cycleLayerIDs
        let cycleIndex = cycleIDs.firstIndex(of: layer.id)
        let inCycle = (cycleIndex != nil)

        return VStack(alignment: .leading, spacing: KM.Space.md) {
            HStack {
                Text("层设置")
                    .font(KM.TypeScale.body(.semibold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Text(layer.id.rawValue)
                    .font(KM.TypeScale.micro(.regular, mono: true))
                    .foregroundStyle(palette.inkMuted)
            }

            KMFormRow(label: "显示名称", palette: palette, labelWidth: 56) {
                KMTextField(
                    placeholder: "层名称",
                    text: Binding<String>(
                        get: { viewModel.draft.keymap.layers[layer.id]?.name ?? "" },
                        set: { nextName in
                            viewModel.mutate(coalesceKey: "layer.name.\(layer.id.rawValue)") { profile in
                                profile.keymap.layers[layer.id]?.name = nextName
                            }
                        }
                    ),
                    palette: palette
                )
            }

            KMCheckboxRow(
                title: "加入 Power 键主循环轮切",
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
                    Text("轮切顺序")
                        .font(KM.TypeScale.caption(.medium))
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    Button("← 前移") {
                        moveCycleLayer(at: idx, delta: -1)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .disabled(idx == 0)

                    Button("后移 →") {
                        moveCycleLayer(at: idx, delta: 1)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .disabled(idx + 1 >= cycleIDs.count)
                }
            }

            hairlineH

            HStack(spacing: KM.Space.xs) {
                if !isBase {
                    Button("设为底座层") {
                        viewModel.mutate { $0.keymap.baseLayerID = layer.id }
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                }

                Button("复制层") {
                    viewModel.showLayerSettingsPopover = false
                    duplicateLayer(layer)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                Spacer(minLength: 0)

                if !isBase {
                    Button("删除") {
                        viewModel.showLayerSettingsPopover = false
                        viewModel.pendingDeleteRefs = viewModel.draft.referencesToLayer(layer.id)
                        viewModel.pendingDeleteLayerID = layer.id
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                }
            }
        }
        .padding(KM.Space.lg)
        .frame(width: 280)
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

                Text(viewModel.isRemotePickEnabled ? "按遥控器直选按键" : "遥控器实时试运行")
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
            .help("开启时按物理遥控器直接高亮选中对应按键并拦截系统动作（防止误触 ⌘Q 退出设置）")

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
            Text("\(boundKeys.count)/13 已绑定 · 点击机身按键切换")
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

                        Text(fullKeyName(keyID))
                            .font(KM.TypeScale.title(.semibold))
                            .foregroundStyle(palette.inkPrimary)

                        Text(keyID.rawValue)
                            .font(KM.TypeScale.caption(.regular, mono: true))
                            .foregroundStyle(palette.inkMuted)

                        Spacer(minLength: KM.Space.sm)

                        if !otherLayers.isEmpty {
                            Menu {
                                Button("复制到全部其他层（\(otherLayers.count) 层）") {
                                    viewModel.mutate { profile in
                                        profile.copyKeyBehavior(from: layerID, key: keyID, to: otherLayers.map(\.id))
                                    }
                                }
                                Divider()
                                ForEach(otherLayers) { target in
                                    Button("复制到「\(target.name)」") {
                                        viewModel.mutate { profile in
                                            profile.copyKeyBehavior(from: layerID, key: keyID, to: [target.id])
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: KM.Space.xxs) {
                                    Text("复制到其他层")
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
                            Button("恢复默认") {
                                updateBehavior { b in
                                    b = builtinDefaultBehavior ?? KeyBehavior()
                                }
                            }
                            .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                            .fixedSize()
                        }

                        if !behavior.isEmpty {
                            Button("清空") {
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
                    title: "单击",
                    codeTag: "Tap",
                    subtitle: behavior.tap?.defaultHUDLabel ?? "未绑定",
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
                            onEnableExternalCommands: { viewModel.appViewModel.setAllowExternalCommands(true) },
                            onRecordingStateChanged: { viewModel.setShortcutRecordingActive($0) }
                        )
                    }
                }

                // 2. Double-Tap Gesture
                gestureCard(
                    title: "双击",
                    codeTag: "Double-Tap",
                    subtitle: behavior.doubleTap?.defaultHUDLabel ?? "未绑定",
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
                            onEnableExternalCommands: { viewModel.appViewModel.setAllowExternalCommands(true) },
                            onRecordingStateChanged: { viewModel.setShortcutRecordingActive($0) }
                        )
                    }
                }

                // 3. Hold Gesture
                gestureCard(
                    title: "长按 / 按住",
                    codeTag: "Hold",
                    subtitle: behavior.hold?.defaultHUDLabel ?? "未绑定",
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
                            onEnableExternalCommands: { viewModel.appViewModel.setAllowExternalCommands(true) },
                            onRecordingStateChanged: { viewModel.setShortcutRecordingActive($0) }
                        )
                    }
                }

                // 4. Per-key label & timing override card
                KMSectionCard(
                    title: "单键微调",
                    badge: "可选",
                    palette: palette
                ) {
                    VStack(alignment: .leading, spacing: KM.Space.sm) {
                        KMFormRow(label: "短标题", palette: palette) {
                            KMTextField(
                                placeholder: "留空自动根据动作生成（用于总览与胶囊）",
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

                        HStack(spacing: KM.Space.xl) {
                            HStack(spacing: KM.Space.sm) {
                                KMCheckboxRow(
                                    title: "长按阈值",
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
                            }

                            HStack(spacing: KM.Space.sm) {
                                KMCheckboxRow(
                                    title: "双击窗口",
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
                            }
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
            Text("新建层")
                .font(KM.TypeScale.title(.semibold))
                .foregroundStyle(palette.inkPrimary)

            KMTextField(placeholder: "例如：笔记 / 演示 / 剪辑", text: $viewModel.newLayerName, palette: palette)

            KMCheckboxRow(
                title: "加入 Power 键主循环切换（取消则作为按需层）",
                isOn: $viewModel.newLayerInCycle,
                palette: palette,
                font: KM.TypeScale.label(.regular)
            )

            Text("新层会自动预置 Power（切层/总览）、Voice（语音）与 TV（工具）锚点键，避免切入后无法切出。")
                .font(KM.TypeScale.caption(.regular))
                .foregroundStyle(palette.inkSecondary)

            HStack {
                Spacer()
                Button("取消") { viewModel.showNewLayerSheet = false }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette))
                Button("创建") {
                    let trimmed = viewModel.newLayerName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let displayName = trimmed.isEmpty ? "新层" : trimmed
                    let newID = viewModel.draft.nextAvailableLayerID(suggestedName: displayName)
                    let baseVoice = viewModel.draft.keymap.baseLayer.bindings[.voice] ?? DefaultKeymap.voiceBehavior
                    let newLayer = Layer(
                        id: newID,
                        name: displayName,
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
        .frame(width: 360)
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
        let copyName = "\(source.name) 副本"
        let newID = viewModel.draft.nextAvailableLayerID(suggestedName: source.id.rawValue + "_copy")
        let copy = Layer(id: newID, name: copyName, accentHex: source.accentHex, bindings: source.bindings)
        viewModel.mutate { profile in
            profile.keymap.layers[newID] = copy
            if profile.keymap.layerOrder.contains(source.id) {
                profile.keymap.layerOrder.append(newID)
            }
        }
        viewModel.selectedLayerID = newID
    }

    private func fullKeyName(_ key: KeyID) -> String {
        switch key {
        case .power: return "电源键"
        case .voice: return "语音键"
        case .up: return "上键"
        case .down: return "下键"
        case .left: return "左键"
        case .right: return "右键"
        case .ok: return "确认键"
        case .back: return "返回键"
        case .home: return "主页键"
        case .menu: return "菜单键"
        case .volUp: return "音量 +"
        case .volDown: return "音量 -"
        case .tv: return "TV 键"
        default: return RC003HardwareSpec.descriptorByKey[key]?.shortLabel ?? key.rawValue
        }
    }
}
