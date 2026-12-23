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
        popover.contentSize = NSSize(width: 310, height: 420)
        popover.contentViewController = NSHostingController(rootView: MenuBarPopoverView(viewModel: viewModel))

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

private struct MenuBarPopoverView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        let snap = viewModel.snapshot

        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                Image(systemName: snap.device != nil ? "av.remote.fill" : "av.remote")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(snap.device != nil ? Color.green : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Keymote")
                        .font(.system(size: 14, weight: .bold))
                    Text(deviceSummary(snap))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(snap.hud.activeLayerName)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.accentColor.opacity(0.16)))
            }

            Divider()

            // Permissions
            VStack(alignment: .leading, spacing: 6) {
                Text("系统权限")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                permissionRow(
                    title: "输入监控（读取 RC003 按键）",
                    granted: snap.permissions.inputMonitoring,
                    onGrant: {
                        Permissions.requestInputMonitoring()
                        Permissions.openSystemSettings(.inputMonitoring)
                    }
                )
                permissionRow(
                    title: "辅助功能（光标 / 滚轮 / 快捷键）",
                    granted: snap.permissions.accessibility,
                    onGrant: {
                        Permissions.requestAccessibilityPrompt()
                        Permissions.openSystemSettings(.accessibility)
                    }
                )
            }

            Divider()

            // Layer Switcher
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("当前层")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(snap.hud.source.badgeText)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 6) {
                    ForEach(snap.hud.availableLayers) { layer in
                        let selected = snap.hud.activeLayerID == layer.id
                        Button(layer.name) {
                            viewModel.selectLayer(layer.id)
                        }
                        .buttonStyle(.bordered)
                        .tint(selected ? .accentColor : .secondary)
                        .controlSize(.small)
                    }
                }
            }

            Divider()

            // Controls
            VStack(alignment: .leading, spacing: 8) {
                Toggle("屏蔽 RC003 原生按键（hidutil）", isOn: Binding(
                    get: { viewModel.snapshot.shieldActive },
                    set: { _ in viewModel.toggleShield() }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)

                Toggle("显示状态 HUD 角标", isOn: $viewModel.hudBadgeEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)

                Toggle("常驻显示 13 键键位卡", isOn: $viewModel.pinWhichKeyCard)
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            .font(.system(size: 12))

            Divider()

            // Status & Footer actions
            Text(snap.statusMessage)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(2)

            HStack {
                Button(viewModel.copiedToast ? "已复制 JSON" : "复制键位 JSON") {
                    viewModel.copyKeymapJSON()
                }
                .controlSize(.small)

                Button("复位") {
                    viewModel.resetAll()
                }
                .controlSize(.small)

                Spacer()

                Button("退出") {
                    NSApp.terminate(nil)
                }
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    private func deviceSummary(_ snap: RuntimeStateSnapshot) -> String {
        if let dev = snap.device {
            return "\(dev.modelNumber) · FW \(dev.firmwareRevision) · 已连接"
        }
        return "未检测到 RC003（按任意键唤醒）"
    }

    private func permissionRow(title: String, granted: Bool, onGrant: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? Color.green : Color.orange)
                .font(.system(size: 12))
            Text(title)
                .font(.system(size: 11))
                .lineLimit(1)
            Spacer()
            if !granted {
                Button("授权") {
                    onGrant()
                }
                .controlSize(.mini)
            }
        }
    }
}
