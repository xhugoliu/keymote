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
    private let onOpenSettings: (SettingsTab?) -> Void
    private var cancellable: AnyCancellable?
    private var lastDisplayedConnected: Bool?

    init(viewModel: AppViewModel, onOpenSettings: @escaping (SettingsTab?) -> Void) {
        self.viewModel = viewModel
        self.onOpenSettings = onOpenSettings
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        popover.behavior = .transient
        let closeAndOpen: (SettingsTab?) -> Void = { [weak popover] tab in
            popover?.performClose(nil)
            onOpenSettings(tab)
        }
        let hosting = NSHostingController(rootView: MenuBarPopoverView(viewModel: viewModel, onOpenSettings: closeAndOpen))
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

    func refreshLocalization() {
        updateStatusButton(snapshot: viewModel.snapshot)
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
    let onOpenSettings: (SettingsTab?) -> Void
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
                    Text("Keymote")
                        .font(KM.TypeScale.title(.semibold))
                        .tracking(-0.3)
                        .foregroundStyle(palette.inkPrimary)

                    HStack(spacing: KM.Space.xxs) {
                        Circle()
                            .fill(connected ? palette.inkPrimary : Color.clear)
                            .overlay(
                                Circle()
                                    .strokeBorder(connected ? palette.inkPrimary : palette.lineStrong, lineWidth: KM.Stroke.regular)
                            )
                            .frame(width: 5, height: 5)

                        Text(deviceSummaryText(snap))
                            .font(KM.TypeScale.caption(.regular, mono: true))
                            .foregroundStyle(palette.inkSecondary)
                            .lineLimit(1)

                        if snap.voice.battery.powerState == .charging || snap.voice.battery.powerState == .externalPowerNotCharging {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(palette.inkSecondary)
                        }
                    }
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
                    grantedPermissionChip(L10n.tr("popover.perm.inputMonitoring"))
                    grantedPermissionChip(L10n.tr("popover.perm.accessibility"))
                    Spacer(minLength: 0)
                }
            } else {
                VStack(alignment: .leading, spacing: KM.Space.xs) {
                    Text(L10n.tr("popover.permissions"))
                        .font(KM.TypeScale.caption(.medium, mono: true))
                        .tracking(0.6)
                        .foregroundStyle(palette.inkSecondary)

                    if !snap.permissions.inputMonitoring {
                        missingPermissionRow(title: L10n.tr("popover.perm.inputMonitoringMissing")) {
                            Permissions.requestInputMonitoring()
                            Permissions.openSystemSettings(.inputMonitoring)
                        }
                    }
                    if !snap.permissions.accessibility {
                        missingPermissionRow(title: L10n.tr("popover.perm.accessibilityMissing")) {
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
                Button(L10n.tr("popover.reset")) {
                    viewModel.resetAll()
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette))

                Spacer()

                Button(L10n.tr("popover.quit")) {
                    NSApp.terminate(nil)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, muted: true))
            }
        }
        .padding(KM.Space.lg)
        .frame(width: 316)
        .background(palette.canvas.ignoresSafeArea())
        .environment(\.locale, viewModel.resolvedLanguage.locale)
    }

    private var hairline: some View {
        Rectangle()
            .fill(palette.line)
            .frame(height: KM.Stroke.hairline)
    }

    private func deviceSummaryText(_ snap: RuntimeStateSnapshot) -> String {
        var parts: [String] = []
        if let dev = snap.device {
            parts.append("\(dev.modelNumber) · FW \(dev.firmwareRevision)")
        } else {
            parts.append(L10n.tr("popover.disconnected"))
        }
        if let level = snap.voice.battery.levelPercent {
            parts.append("\(level)%")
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
                Text(L10n.tr("popover.currentLayer"))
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
                            HStack(spacing: KM.Space.xxs) {
                                Image(systemName: layer.icon)
                                    .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? palette.activeInk : palette.inkSecondary)
                                Text(layer.name)
                                    .font(KM.TypeScale.label(selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? palette.activeInk : palette.inkSecondary)
                                    .lineLimit(1)
                            }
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
                        Image(systemName: snap.hud.activeLayerIcon)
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
                Text(L10n.tr("popover.config"))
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
                        Text(L10n.tr("popover.configErrorsCount", cfg.errors.count))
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

                    Text(L10n.tr("popover.externalCommandsCount", cfg.externalCommands.count))
                        .font(KM.TypeScale.caption(.regular))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    Button(cfg.allowExternalCommands ? L10n.tr("popover.allowed") : L10n.tr("popover.allow")) {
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
                Button(L10n.tr("popover.settings")) {
                    onOpenSettings(cfg.hasLoadErrors ? .configAndSecurity : nil)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, prominent: true, compact: true))

                Button(L10n.tr("popover.openFile")) {
                    viewModel.openConfigFile()
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                if cfg.isCustomFilePresent || cfg.hasLoadErrors {
                    Button(L10n.tr("popover.reload")) {
                        viewModel.reloadConfigFromDisk()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                }

                Spacer(minLength: 0)

                if viewModel.copiedToast {
                    Text(L10n.tr("popover.copiedConfig"))
                        .font(KM.TypeScale.caption(.medium, mono: true))
                        .foregroundStyle(palette.inkSecondary)
                } else if viewModel.copiedBundleIDToast {
                    Text(L10n.tr("popover.copiedAppID"))
                        .font(KM.TypeScale.caption(.medium, mono: true))
                        .foregroundStyle(palette.inkSecondary)
                }

                Menu {
                    Button(L10n.tr("popover.copyEffectiveJSON")) {
                        viewModel.copyEffectiveConfigJSON()
                    }

                    Button(L10n.tr("popover.revealInFinder")) {
                        viewModel.revealConfigInFinder()
                    }

                    Divider()

                    if let bundleID = snap.frontmostBundleID {
                        Button(L10n.tr("popover.copyFrontmostAppID", bundleID)) {
                            viewModel.copyFrontmostBundleID()
                        }
                    } else {
                        Button(L10n.tr("popover.copyFrontmostAppIDNone")) {}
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
                Text(L10n.tr("popover.voiceMic"))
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
                Text(L10n.tr("popover.remoteGain"))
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
                missingPermissionRow(title: L10n.tr("popover.perm.bluetoothMissing")) {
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

                    Text(L10n.tr("popover.driverMissing"))
                        .font(KM.TypeScale.caption(.regular))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    Button(viewModel.copiedDriverInstallToast ? L10n.tr("popover.copiedCmd") : L10n.tr("popover.copyInstallCmd")) {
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
                    Text(L10n.tr("popover.loopbackChannel", vmic.name))
                        .font(KM.TypeScale.caption(.regular, mono: true))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button(viewModel.copiedDriverInstallToast ? L10n.tr("popover.copiedCmd") : L10n.tr("popover.installNativeDriver")) {
                        viewModel.copyDriverInstallCommand()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, muted: true, compact: true))
                }
            }
        }
    }

    private func remoteMicMenuTitle(_ voice: VoiceSessionSnapshot) -> String {
        if let vmic = voice.activeVirtualMic {
            return vmic.isKeymoteVirtualMic
                ? L10n.tr("popover.remoteMicTitleNative")
                : L10n.tr("popover.remoteMicTitleVia", vmic.name)
        }
        return L10n.tr("popover.remoteMicTitleNeedDriver")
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
            return voice.defaultSystemInputName != nil ? L10n.tr("popover.voiceStatus.ready") : L10n.tr("popover.voiceStatus.systemDefault")
        case .audioDevice(let uid, _):
            if voice.availableInputs.contains(where: { $0.uid == uid }) {
                return voice.isToggleSessionActive ? L10n.tr("popover.voiceStatus.active") : L10n.tr("popover.voiceStatus.ready")
            }
            return L10n.tr("popover.voiceStatus.disconnected")
        case .remoteMic:
            if voice.activeVirtualMic == nil {
                return L10n.tr("popover.voiceStatus.noDriver")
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
        guard snap.statusIsAlert else { return nil }
        let msg = snap.statusMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        return msg.isEmpty ? nil : msg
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

            Button(L10n.tr("popover.perm.grant")) {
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
