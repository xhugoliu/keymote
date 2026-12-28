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

    init(viewModel: AppViewModel) {
        self.viewModel = viewModel
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        popover.behavior = .transient
        let hosting = NSHostingController(rootView: MenuBarPopoverView(viewModel: viewModel))
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "av.remote", accessibilityDescription: "Keymote")
            button.imagePosition = .imageLeading
            button.action = #selector(togglePopover(_:))
            button.target = self
        }

        cancellable = viewModel.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] snapshot in
                self?.updateStatusButton(snapshot: snapshot)
            }
    }

    private func updateStatusButton(snapshot: RuntimeStateSnapshot) {
        guard let button = statusItem.button else { return }
        let connected = snapshot.device != nil
        let symbolName = connected ? "av.remote.fill" : "av.remote"
        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Keymote")
        button.alphaValue = connected ? 1.0 : 0.6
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
        let showSourceHint = snap.hud.source.badgeText != snap.hud.activeLayerName
        let alertMessage = actionableStatusMessage(for: snap)

        VStack(alignment: .leading, spacing: KM.Space.md) {
            // 1. Identity & Connection Header
            HStack(alignment: .center, spacing: KM.Space.sm) {
                Image(systemName: connected ? "av.remote.fill" : "av.remote")
                    .font(.system(size: 15, weight: .medium))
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

                VStack(alignment: .leading, spacing: 2) {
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
            VStack(alignment: .leading, spacing: KM.Space.xs) {
                HStack {
                    Text("当前层")
                        .font(KM.TypeScale.caption(.medium, mono: true))
                        .tracking(0.6)
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    if showSourceHint {
                        Text(snap.hud.source.badgeText)
                            .font(KM.TypeScale.caption(.regular, mono: true))
                            .foregroundStyle(palette.inkMuted)
                    }
                }

                HStack(spacing: KM.Space.xxs) {
                    ForEach(snap.hud.availableLayers) { layer in
                        let selected = snap.hud.activeLayerID == layer.id
                        Button {
                            viewModel.selectLayer(layer.id)
                        } label: {
                            Text(layer.name)
                                .font(KM.TypeScale.label(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? palette.activeInk : palette.inkSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                        .fill(selected ? palette.activeFill : Color.clear)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                        .fill(palette.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                                .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                        )
                )
            }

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
                Button(viewModel.copiedToast ? "已复制 JSON" : "复制键位 JSON") {
                    viewModel.copyKeymapJSON()
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette))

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
        if let dev = snap.device {
            return "\(dev.modelNumber) · FW \(dev.firmwareRevision)"
        }
        return "未连接 · 按任意键唤醒"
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
        HStack(spacing: 4) {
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
        .padding(.horizontal, KM.Space.sm)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                .fill(palette.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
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
        configuration.label
            .font(compact ? KM.TypeScale.caption(.medium) : KM.TypeScale.label(.medium))
            .foregroundStyle(
                warningHighlight
                    ? palette.warning
                    : (muted ? palette.inkSecondary : palette.inkPrimary)
            )
            .padding(.horizontal, compact ? 8 : 10)
            .padding(.vertical, compact ? 3 : 5)
            .background(
                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                    .fill(configuration.isPressed ? palette.surface : palette.surfaceRaised)
                    .overlay(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .strokeBorder(
                                warningHighlight ? palette.warning.opacity(0.60) : palette.line,
                                lineWidth: KM.Stroke.hairline
                            )
                    )
            )
    }
}
