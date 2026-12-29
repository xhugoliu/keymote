import AppKit
import Combine
import KeymoteCore
import KeymoteMac
import SwiftUI

@MainActor
final class StatusBarController {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let viewModel: AppViewModel
    private var cancellable: AnyCancellable?
    private var lastDisplayedConnected: Bool?

    init(viewModel: AppViewModel) {
        self.viewModel = viewModel
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        popover.behavior = .transient
        let hosting = NSHostingController(rootView: MenuBarPopoverView(viewModel: viewModel))
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting

        if let button = statusItem.button {
            let initialConnected = viewModel.snapshot.device != nil
            button.image = Self.statusBarImage(connected: initialConnected)
            button.alphaValue = 1.0
            button.imagePosition = .imageLeading
            button.action = #selector(togglePopover(_:))
            button.target = self
            self.lastDisplayedConnected = initialConnected
        }

        cancellable = viewModel.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] snapshot in
                self?.updateStatusButton(snapshot: snapshot)
            }
    }

    private static func statusBarImage(connected: Bool) -> NSImage? {
        if let mark = KeymoteBrandIcons.templateMark(size: 18, connected: connected) {
            return mark
        }
        let symbolName = connected ? "av.remote.fill" : "av.remote"
        return NSImage(systemSymbolName: symbolName, accessibilityDescription: "Keymote")
    }

    private func updateStatusButton(snapshot: RuntimeStateSnapshot) {
        guard let button = statusItem.button else { return }
        let connected = snapshot.device != nil
        if lastDisplayedConnected != connected || button.image == nil {
            button.image = Self.statusBarImage(connected: connected)
            lastDisplayedConnected = connected
        }
        button.alphaValue = 1.0
        button.toolTip = "Keymote · \(snapshot.hud.activeLayerName) · \(snapshot.statusMessage)"
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            viewModel.runtime.refreshPermissions()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

// MARK: - Adaptive CrAnE Paper-and-Ink Menu Bar Popover (4A, Zero Redundancy)

private struct MenuBarPopoverView: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var palette: KM.PopoverPalette {
        KM.PopoverPalette.forScheme(colorScheme)
    }

    var body: some View {
        let snap = viewModel.snapshot
        let connected = snap.device != nil
        let sourceBadge = snap.hud.source.badgeText
        let alertMessage = actionableStatusMessage(for: snap)

        VStack(alignment: .leading, spacing: KM.Space.md) {
            // 1. Identity & Connection Header
            HStack(alignment: .center, spacing: KM.Space.sm) {
                KeymoteMarkIcon(size: 15, connected: connected)
                    .foregroundStyle(connected ? palette.inkPrimary : palette.inkMuted)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .fill(palette.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                    .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                            )
                    )

                VStack(alignment: .leading, spacing: KM.Space.xxxs) {
                    HStack(spacing: KM.Space.xs) {
                        Text("Keymote")
                            .font(KM.TypeScale.title(.semibold))
                            .tracking(-0.3)
                            .foregroundStyle(palette.inkPrimary)

                        Circle()
                            .fill(connected ? palette.inkPrimary : Color.clear)
                            .overlay(
                                Circle()
                                    .strokeBorder(connected ? palette.inkPrimary : palette.lineStrong, lineWidth: KM.Stroke.regular)
                            )
                            .frame(width: 5, height: 5)
                    }

                    Text(deviceSummary(snap))
                        .font(KM.TypeScale.caption(.regular, mono: true))
                        .foregroundStyle(palette.inkSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }

            hairline

            // 2. Layer Switcher (single source of truth for current layer)
            layerSwitcherSection(snap, sourceBadge: sourceBadge)

            // 2.5 Voice Microphone Source & Routing
            voiceMicSection(snap)

            // 2.75 External Declarative Configuration & Command Security
            configSection(snap)

            // 3. System Permissions (compact 1-line summary when all granted; actionable rows only when missing)
            if snap.permissions.allGranted {
                HStack(spacing: KM.Space.md) {
                    grantedPermissionChip("输入监控")
                    grantedPermissionChip("辅助功能")
                    Spacer(minLength: 0)
                }
            } else {
                VStack(alignment: .leading, spacing: KM.Space.xs) {
                    Text("系统权限")
                        .font(KM.TypeScale.caption(.medium, mono: true))
                        .tracking(0.6)
                        .foregroundStyle(palette.inkSecondary)

                    if !snap.permissions.inputMonitoring {
                        missingPermissionRow(title: "输入监控（读取按键）") {
                            Permissions.requestInputMonitoring()
                            Permissions.openSystemSettings(.inputMonitoring)
                        }
                    }
                    if !snap.permissions.accessibility {
                        missingPermissionRow(title: "辅助功能（键鼠合成）") {
                            Permissions.requestAccessibilityPrompt()
                            Permissions.openSystemSettings(.accessibility)
                        }
                    }
                }
            }

            // 4. Diagnostic / Error Readout (shown only when non-redundant with Header)
            if let alertMessage {
                Text(alertMessage)
                    .font(KM.TypeScale.caption(.regular, mono: true))
                    .foregroundStyle(palette.warning)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            hairline

            // 5. Monochrome Actions
            HStack(spacing: KM.Space.xs) {
                Button("复位") {
                    viewModel.resetAll()
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette))

                Spacer()

                Button("退出") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, muted: true))
            }
        }
        .padding(KM.Space.lg)
        .frame(width: 300)
        .background(palette.canvas.ignoresSafeArea())
    }

    private var hairline: some View {
        Rectangle()
            .fill(palette.line)
            .frame(height: KM.Stroke.hairline)
    }

    private func deviceSummary(_ snap: RuntimeStateSnapshot) -> String {
        var parts: [String] = []
        if let dev = snap.device {
            parts.append("\(dev.modelNumber) · FW \(dev.firmwareRevision)")
        } else {
            parts.append("未连接 · 按任意键唤醒")
        }
        if let batteryLabel = snap.voice.battery.compactLabel {
            parts.append(batteryLabel)
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func layerSwitcherSection(_ snap: RuntimeStateSnapshot, sourceBadge: String?) -> some View {
        let layers = snap.hud.availableLayers
        let cycleLayers = layers.filter(\.isCycleLayer)
        let onDemandLayers = layers.filter { !$0.isCycleLayer }
        let useDropdown = layers.count > 3 || !onDemandLayers.isEmpty

        VStack(alignment: .leading, spacing: KM.Space.xs) {
            HStack {
                Text("当前层")
                    .font(KM.TypeScale.caption(.medium, mono: true))
                    .tracking(0.6)
                    .foregroundStyle(palette.inkSecondary)
                Spacer()
                if let sourceBadge {
                    Text(sourceBadge)
                        .font(KM.TypeScale.caption(.regular, mono: true))
                        .foregroundStyle(palette.inkMuted)
                }
            }

            if !useDropdown {
                HStack(spacing: KM.Space.xxs) {
                    ForEach(layers) { layer in
                        let selected = snap.hud.activeLayerID == layer.id
                        Button {
                            viewModel.selectLayer(layer.id)
                        } label: {
                            Text(layer.name)
                                .font(KM.TypeScale.label(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? palette.activeInk : palette.inkSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, KM.Space.xxs)
                                .background(
                                    RoundedRectangle(cornerRadius: KM.Layout.segmentedInnerRadius, style: .continuous)
                                        .fill(selected ? palette.activeFill : Color.clear)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(KM.Layout.segmentedInset)
                .background(
                    RoundedRectangle(cornerRadius: KM.Layout.segmentedOuterRadius, style: .continuous)
                        .fill(palette.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: KM.Layout.segmentedOuterRadius, style: .continuous)
                                .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                        )
                )
            } else {
                Menu {
                    ForEach(cycleLayers) { layer in
                        Button {
                            viewModel.selectLayer(layer.id)
                        } label: {
                            menuItemLabel(layer.name, selected: snap.hud.activeLayerID == layer.id)
                        }
                    }

                    if !onDemandLayers.isEmpty {
                        Divider()
                        ForEach(onDemandLayers) { layer in
                            let suffix = layer.roleBadge.map { " · \($0)" } ?? ""
                            Button {
                                viewModel.selectLayer(layer.id)
                            } label: {
                                menuItemLabel("\(layer.name)\(suffix)", selected: snap.hud.activeLayerID == layer.id)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: KM.Space.sm) {
                        Image(systemName: "square.stack.3d.up")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.inkPrimary)

                        Text(snap.hud.activeLayerName)
                            .font(KM.TypeScale.label(.medium))
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)

                        if let activeItem = layers.first(where: { $0.id == snap.hud.activeLayerID }),
                           let role = activeItem.roleBadge {
                            Text(role)
                                .font(KM.TypeScale.micro(.medium, mono: true))
                                .foregroundStyle(palette.inkMuted)
                        }

                        Spacer(minLength: 0)

                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(palette.inkMuted)
                    }
                    .padding(KM.Space.sm)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                            .fill(palette.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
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
    }

    @ViewBuilder
    private func configSection(_ snap: RuntimeStateSnapshot) -> some View {
        let cfg = snap.config
        let hasIssue = cfg.hasLoadErrors || !cfg.warnings.isEmpty

        VStack(alignment: .leading, spacing: KM.Space.xs) {
            HStack(spacing: KM.Space.xs) {
                Text("配置")
                    .font(KM.TypeScale.caption(.medium, mono: true))
                    .tracking(0.6)
                    .foregroundStyle(palette.inkSecondary)

                Spacer()

                Text(cfg.shortStatusTag)
                    .font(KM.TypeScale.caption(.regular, mono: true))
                    .foregroundStyle(hasIssue ? palette.warning : palette.inkMuted)
                    .lineLimit(1)
            }

            if cfg.hasLoadErrors, let firstError = cfg.errors.first {
                VStack(alignment: .leading, spacing: KM.Space.xxxs) {
                    Text(firstError.formattedSummary)
                        .font(KM.TypeScale.caption(.regular, mono: true))
                        .foregroundStyle(palette.warning)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    if cfg.errors.count > 1 {
                        Text("共 \(cfg.errors.count) 处错误 · 已保持上一有效版本")
                            .font(KM.TypeScale.micro(.regular, mono: true))
                            .foregroundStyle(palette.inkMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(KM.Space.sm)
                .background(
                    RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                        .fill(palette.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                                .strokeBorder(palette.warning.opacity(0.45), lineWidth: KM.Stroke.hairline)
                        )
                )
            } else if let firstWarn = cfg.warnings.first {
                Text(firstWarn.formattedSummary)
                    .font(KM.TypeScale.caption(.regular, mono: true))
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !cfg.externalCommands.isEmpty {
                HStack(spacing: KM.Space.xs) {
                    Circle()
                        .fill(cfg.allowExternalCommands ? palette.inkPrimary : palette.warning)
                        .frame(width: 5, height: 5)

                    Text("外部命令（\(cfg.externalCommands.count)）")
                        .font(KM.TypeScale.caption(.regular))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    Button(cfg.allowExternalCommands ? "已允许" : "允许执行") {
                        viewModel.setAllowExternalCommands(!cfg.allowExternalCommands)
                    }
                    .buttonStyle(
                        KMMonochromeButtonStyle(
                            palette: palette,
                            warningHighlight: !cfg.allowExternalCommands,
                            compact: true
                        )
                    )
                }
                .padding(.leading, KM.Layout.actionRowLeadingPad)
                .padding(.trailing, KM.Layout.actionRowControlPad)
                .padding(.vertical, KM.Layout.actionRowControlPad)
                .background(
                    RoundedRectangle(cornerRadius: KM.Layout.actionRowOuterRadius, style: .continuous)
                        .fill(palette.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: KM.Layout.actionRowOuterRadius, style: .continuous)
                                .strokeBorder(
                                    cfg.allowExternalCommands ? palette.line : palette.warning.opacity(0.45),
                                    lineWidth: KM.Stroke.hairline
                                )
                        )
                )
            }

            HStack(spacing: KM.Space.xs) {
                Button("打开配置") {
                    viewModel.openConfigFile()
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                if cfg.isCustomFilePresent || cfg.hasLoadErrors {
                    Button("重载") {
                        viewModel.reloadConfigFromDisk()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                }

                Spacer(minLength: 0)

                if viewModel.copiedToast {
                    Text("已复制配置")
                        .font(KM.TypeScale.caption(.medium, mono: true))
                        .foregroundStyle(palette.inkSecondary)
                } else if viewModel.copiedBundleIDToast {
                    Text("已复制 App ID")
                        .font(KM.TypeScale.caption(.medium, mono: true))
                        .foregroundStyle(palette.inkSecondary)
                }

                Menu {
                    Button("复制完整生效配置（JSON）") {
                        viewModel.copyEffectiveConfigJSON()
                    }

                    Button("在访达中显示配置目录") {
                        viewModel.revealConfigInFinder()
                    }

                    Divider()

                    if let bundleID = snap.frontmostBundleID {
                        Button("复制前台 App ID：\(bundleID)") {
                            viewModel.copyFrontmostBundleID()
                        }
                    } else {
                        Button("复制前台 App ID（暂无）") {}
                            .disabled(true)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: 26, height: KM.Layout.compactControlHeight)
                        .background(
                            RoundedRectangle(cornerRadius: KM.Layout.actionRowInnerRadius, style: .continuous)
                                .fill(palette.surfaceRaised)
                                .overlay(
                                    RoundedRectangle(cornerRadius: KM.Layout.actionRowInnerRadius, style: .continuous)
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
    }

    @ViewBuilder
    private func voiceMicSection(_ snap: RuntimeStateSnapshot) -> some View {
        let voice = snap.voice
        let selected = voice.config.selectedSource

        VStack(alignment: .leading, spacing: KM.Space.xs) {
            HStack(spacing: KM.Space.xs) {
                Text("语音麦源")
                    .font(KM.TypeScale.caption(.medium, mono: true))
                    .tracking(0.6)
                    .foregroundStyle(palette.inkSecondary)

                Spacer()

                Text(voiceStatusTag(snap))
                    .font(KM.TypeScale.caption(.regular, mono: true))
                    .foregroundStyle(voiceStatusNeedsAttention(snap) ? palette.warning : palette.inkMuted)
                    .lineLimit(1)
            }

            Menu {
                Button {
                    viewModel.selectVoiceMicSource(.systemDefault)
                } label: {
                    menuItemLabel(voice.formattedSourceLabel(.systemDefault), selected: selected == .systemDefault)
                }

                Button {
                    viewModel.selectVoiceMicSource(.remoteMic)
                } label: {
                    menuItemLabel(remoteMicMenuTitle(voice), selected: selected.isRemoteMic)
                }

                if !voice.physicalInputs.isEmpty {
                    Divider()
                    ForEach(voice.physicalInputs) { device in
                        Button {
                            viewModel.selectVoiceMicSource(.audioDevice(uid: device.uid, name: device.name))
                        } label: {
                            let isSelected = selected.stableID == "device:\(device.uid)"
                            menuItemLabel("\(device.name) · \(device.transport.shortLabel)", selected: isSelected)
                        }
                    }
                }
            } label: {
                HStack(spacing: KM.Space.sm) {
                    Image(systemName: selected.isRemoteMic ? "mic.fill" : "mic")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)

                    Text(voice.formattedSourceLabel(selected))
                        .font(KM.TypeScale.label(.medium))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 0)

                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                }
                .padding(KM.Space.sm)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                        .fill(palette.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                                .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                        )
                )
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)

            if selected != .systemDefault {
                HStack(spacing: KM.Space.xxs) {
                    ForEach(VoiceMicRoutingMode.allCases, id: \.self) { mode in
                        let isSelected = voice.config.routingMode == mode
                        Button {
                            viewModel.setVoiceRoutingMode(mode)
                        } label: {
                            Text(mode.displayName)
                                .font(KM.TypeScale.caption(isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? palette.activeInk : palette.inkSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, KM.Space.xxs)
                                .background(
                                    RoundedRectangle(cornerRadius: KM.Layout.segmentedInnerRadius, style: .continuous)
                                        .fill(isSelected ? palette.activeFill : Color.clear)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(mode.shortDescription)
                    }
                }
                .padding(KM.Layout.segmentedInset)
                .background(
                    RoundedRectangle(cornerRadius: KM.Layout.segmentedOuterRadius, style: .continuous)
                        .fill(palette.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: KM.Layout.segmentedOuterRadius, style: .continuous)
                                .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                        )
                )
            }

            if selected.isRemoteMic {
                remoteMicControls(snap)
            }
        }
    }

    @ViewBuilder
    private func remoteMicControls(_ snap: RuntimeStateSnapshot) -> some View {
        let voice = snap.voice

        VStack(alignment: .leading, spacing: KM.Space.xs) {
            // Gain stepper (50%..400% in 25% steps)
            HStack(spacing: KM.Space.xs) {
                Text("遥控器增益")
                    .font(KM.TypeScale.caption(.regular))
                    .foregroundStyle(palette.inkSecondary)

                Spacer()

                Button("−") {
                    viewModel.setRemoteMicGainPercent(voice.config.remoteMicGainPercent - 25)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .disabled(voice.config.remoteMicGainPercent <= 50)

                Text("\(voice.config.remoteMicGainPercent)%")
                    .font(KM.TypeScale.caption(.medium, mono: true))
                    .foregroundStyle(palette.inkPrimary)
                    .frame(width: 40, alignment: .center)

                Button("+") {
                    viewModel.setRemoteMicGainPercent(voice.config.remoteMicGainPercent + 25)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .disabled(voice.config.remoteMicGainPercent >= 400)
            }

            // Bluetooth authorization row if needed
            if snap.permissions.bluetooth != .authorized || voice.bleState == .unauthorized {
                missingPermissionRow(title: "蓝牙（遥控器收音）") {
                    if snap.permissions.bluetooth == .denied || snap.permissions.bluetooth == .restricted {
                        Permissions.openSystemSettings(.bluetooth)
                    } else {
                        viewModel.requestBluetoothAudio()
                    }
                }
            }

            // Virtual mic driver status row
            if voice.activeVirtualMic == nil {
                HStack(spacing: KM.Space.xs) {
                    Circle()
                        .fill(palette.warning)
                        .frame(width: 5, height: 5)

                    Text("未检测到虚拟麦驱动")
                        .font(KM.TypeScale.caption(.regular))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    Button(viewModel.copiedDriverInstallToast ? "已复制命令" : "复制安装命令") {
                        viewModel.copyDriverInstallCommand()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                }
                .padding(.leading, KM.Layout.actionRowLeadingPad)
                .padding(.trailing, KM.Layout.actionRowControlPad)
                .padding(.vertical, KM.Layout.actionRowControlPad)
                .background(
                    RoundedRectangle(cornerRadius: KM.Layout.actionRowOuterRadius, style: .continuous)
                        .fill(palette.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: KM.Layout.actionRowOuterRadius, style: .continuous)
                                .strokeBorder(palette.warning.opacity(0.45), lineWidth: KM.Stroke.hairline)
                        )
                )
            } else if let vmic = voice.activeVirtualMic, !vmic.isKeymoteVirtualMic {
                HStack(spacing: KM.Space.xs) {
                    Text("回环通道：\(vmic.name)")
                        .font(KM.TypeScale.caption(.regular, mono: true))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button(viewModel.copiedDriverInstallToast ? "已复制" : "装原生驱动") {
                        viewModel.copyDriverInstallCommand()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, muted: true, compact: true))
                }
            }
        }
    }

    private func remoteMicMenuTitle(_ voice: VoiceSessionSnapshot) -> String {
        if let vmic = voice.activeVirtualMic {
            let suffix = vmic.isKeymoteVirtualMic ? "（KeymoteMic）" : "（经 \(vmic.name)）"
            return "遥控器麦\(suffix)"
        }
        return "遥控器麦（需装驱动）"
    }

    private func menuItemLabel(_ title: String, selected: Bool) -> some View {
        HStack {
            Text(title)
            if selected {
                Image(systemName: "checkmark")
            }
        }
    }

    private func voiceStatusTag(_ snap: RuntimeStateSnapshot) -> String {
        let voice = snap.voice
        switch voice.config.selectedSource {
        case .systemDefault:
            return voice.defaultSystemInputName != nil ? "已就绪" : "系统默认"
        case .audioDevice(let uid, _):
            if voice.availableInputs.contains(where: { $0.uid == uid }) {
                return voice.isToggleSessionActive ? "语音中" : "已就绪"
            }
            return "设备已断开"
        case .remoteMic:
            if voice.activeVirtualMic == nil {
                return "缺虚拟麦"
            }
            return voice.bleState.shortLabel
        }
    }

    private func voiceStatusNeedsAttention(_ snap: RuntimeStateSnapshot) -> Bool {
        let voice = snap.voice
        switch voice.config.selectedSource {
        case .systemDefault:
            return false
        case .audioDevice(let uid, _):
            return !voice.availableInputs.contains(where: { $0.uid == uid })
        case .remoteMic:
            return voice.activeVirtualMic == nil || !voice.bleState.isReadyForAudio
        }
    }

    /// Suppresses routine connection messages already represented in the header; surfaces only real alerts.
    private func actionableStatusMessage(for snap: RuntimeStateSnapshot) -> String? {
        let msg = snap.statusMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !msg.isEmpty else { return nil }
        let routinePrefixes = [
            "已连接 ",
            "等待 RC003",
            "RC003 已断开",
            "正在初始化",
            "已恢复 RC003 原生按键屏蔽",
        ]
        if routinePrefixes.contains(where: { msg.hasPrefix($0) }) {
            return nil
        }
        return msg
    }

    private func grantedPermissionChip(_ title: String) -> some View {
        HStack(spacing: KM.Space.xxs) {
            Image(systemName: "checkmark")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(palette.inkMuted)
            Text(title)
                .font(KM.TypeScale.caption(.regular))
                .foregroundStyle(palette.inkSecondary)
        }
    }

    private func missingPermissionRow(title: String, onGrant: @escaping () -> Void) -> some View {
        HStack(spacing: KM.Space.sm) {
            Circle()
                .fill(palette.warning)
                .frame(width: 5, height: 5)

            Text(title)
                .font(KM.TypeScale.label(.regular))
                .foregroundStyle(palette.inkPrimary)
                .lineLimit(1)

            Spacer(minLength: KM.Space.xxs)

            Button("授权") {
                onGrant()
            }
            .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
        }
        .padding(.leading, KM.Layout.actionRowLeadingPad)
        .padding(.trailing, KM.Layout.actionRowControlPad)
        .padding(.vertical, KM.Layout.actionRowControlPad)
        .background(
            RoundedRectangle(cornerRadius: KM.Layout.actionRowOuterRadius, style: .continuous)
                .fill(palette.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Layout.actionRowOuterRadius, style: .continuous)
                        .strokeBorder(palette.warning.opacity(0.45), lineWidth: KM.Stroke.hairline)
                )
        )
    }
}

private struct KMMonochromeButtonStyle: ButtonStyle {
    let palette: KM.PopoverPalette
    var warningHighlight: Bool = false
    var muted: Bool = false
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let radius = compact ? KM.Layout.actionRowInnerRadius : KM.Radius.sm
        configuration.label
            .font(compact ? KM.TypeScale.caption(.medium) : KM.TypeScale.label(.medium))
            .foregroundStyle(
                warningHighlight
                    ? palette.warning
                    : (muted ? palette.inkSecondary : palette.inkPrimary)
            )
            .padding(.horizontal, compact ? KM.Space.sm : KM.Space.md)
            .padding(.vertical, compact ? KM.Space.xxs : KM.Space.xs)
            .frame(minHeight: compact ? KM.Layout.compactControlHeight : nil)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(configuration.isPressed ? palette.surface : palette.surfaceRaised)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(
                                warningHighlight ? palette.warning.opacity(0.60) : palette.line,
                                lineWidth: KM.Stroke.hairline
                            )
                    )
            )
    }
}
