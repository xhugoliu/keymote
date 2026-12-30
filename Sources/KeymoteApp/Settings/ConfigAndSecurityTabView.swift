import AppKit
import KeymoteCore
import SwiftUI

struct ConfigAndSecurityTabView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let palette: KM.PopoverPalette

    var body: some View {
        VStack(spacing: 0) {
            KMPageHeader(
                title: "配置与安全",
                subtitle: "管理声明式 JSONC 配置文件、外部命令安全边界与实时语义校验。",
                palette: palette
            )

            KMScrollView(palette: palette) {
                VStack(alignment: .leading, spacing: KM.Space.lg) {
                    fileAndActionsCard
                    externalCommandsSecurityCard
                    diagnosticsCard
                    patchPreviewCard
                }
                .padding(.horizontal, KM.Space.xl)
                .padding(.vertical, KM.Space.lg)
            }
        }
        .alert("恢复全部内置默认配置", isPresented: $viewModel.showResetConfirm) {
            Button("取消", role: .cancel) {}
            Button("恢复内置默认", role: .destructive) {
                viewModel.resetToBuiltinDefault()
            }
        } message: {
            Text("所有自定义层、按键映射、应用规则与手势参数将恢复为出厂内置预设（可通过 ⌘Z 撤销）。")
        }
    }

    // MARK: - 1. File Location & Actions

    private var fileAndActionsCard: some View {
        let cfg = viewModel.snapshot.config

        return KMSectionCard(
            title: "声明式配置文件",
            badge: cfg.shortStatusTag,
            subtitle: "GUI 改动自动以最小增量 JSON 写入 config.jsonc，同时保持与外部编辑器及 AI Agent 双向热重载同步。",
            palette: palette
        ) {
            VStack(alignment: .leading, spacing: KM.Space.sm) {
                HStack(spacing: KM.Space.sm) {
                    Text("路径")
                        .font(KM.TypeScale.caption(.medium, mono: true))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: 42, alignment: .leading)
                    Text(cfg.configFileURL.path)
                        .font(KM.TypeScale.caption(.regular, mono: true))
                        .foregroundStyle(palette.inkPrimary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }

                if let bakURL = viewModel.lastBackupURL {
                    HStack(spacing: KM.Space.sm) {
                        Text("备份")
                            .font(KM.TypeScale.caption(.medium, mono: true))
                            .foregroundStyle(palette.inkMuted)
                            .frame(width: 42, alignment: .leading)
                        Text(bakURL.path)
                            .font(KM.TypeScale.caption(.regular, mono: true))
                            .foregroundStyle(palette.inkSecondary)
                            .textSelection(.enabled)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                HStack(spacing: KM.Space.xs) {
                    Button("在外部编辑器打开") {
                        viewModel.appViewModel.openConfigFile()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button("在访达中显示") {
                        viewModel.appViewModel.revealConfigInFinder()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button("从磁盘重新加载") {
                        viewModel.appViewModel.reloadConfigFromDisk()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button(viewModel.appViewModel.copiedToast ? "已复制完整 JSON" : "复制完整生效配置") {
                        viewModel.appViewModel.copyEffectiveConfigJSON()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Spacer()

                    Button("恢复内置默认") {
                        viewModel.showResetConfirm = true
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                }
            }
        }
    }

    // MARK: - 2. External Commands Security Audit

    private var externalCommandsSecurityCard: some View {
        let cfg = viewModel.snapshot.config
        let commands = viewModel.draft.externalCommands()

        return KMSectionCard(
            title: "外部命令安全边界",
            badge: "runCommand",
            subtitle: "默认关闭以防止导入外部配置时意外执行本机 CLI；开启后以下列出的命令将被放行。",
            palette: palette
        ) {
            VStack(alignment: .leading, spacing: KM.Space.sm) {
                HStack {
                    Text("允许执行配置中的外部命令")
                        .font(KM.TypeScale.label(.medium))
                        .foregroundStyle(palette.inkPrimary)
                    Spacer()
                    KMToggleSwitch(
                        isOn: Binding<Bool>(
                            get: { cfg.allowExternalCommands },
                            set: { viewModel.appViewModel.setAllowExternalCommands($0) }
                        ),
                        palette: palette
                    )
                }

                if commands.isEmpty {
                    Text("当前配置未包含任何外部命令动作。")
                        .font(KM.TypeScale.caption(.regular))
                        .foregroundStyle(palette.inkMuted)
                } else {
                    VStack(alignment: .leading, spacing: KM.Space.xxs) {
                        ForEach(commands, id: \.self) { spec in
                            let validExec = FileManager.default.isExecutableFile(atPath: spec.executable)
                            HStack(spacing: KM.Space.xs) {
                                Circle()
                                    .fill(validExec ? palette.inkPrimary : palette.warning)
                                    .frame(width: 5, height: 5)
                                Text(spec.executable)
                                    .font(KM.TypeScale.caption(.medium, mono: true))
                                    .foregroundStyle(palette.inkPrimary)
                                if !spec.arguments.isEmpty {
                                    Text(spec.arguments.joined(separator: " "))
                                        .font(KM.TypeScale.caption(.regular, mono: true))
                                        .foregroundStyle(palette.inkSecondary)
                                }
                                Spacer()
                                if let label = spec.label {
                                    Text(label)
                                        .font(KM.TypeScale.micro(.regular))
                                        .foregroundStyle(palette.inkMuted)
                                }
                            }
                            .padding(.horizontal, KM.Space.sm)
                            .padding(.vertical, KM.Space.xxs)
                            .background(
                                RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                    .fill(palette.canvas)
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3. Real-Time Diagnostics

    private var diagnosticsCard: some View {
        let diskErrors = viewModel.snapshot.config.hasLoadErrors ? viewModel.snapshot.config.errors : []
        let allDiags = diskErrors + viewModel.diagnostics

        return KMSectionCard(
            title: "配置语义校验",
            subtitle: "实时检测引用完整性、数值边界与可达性；存在 Error 时严格保持上一有效版本。",
            palette: palette
        ) {
            if allDiags.isEmpty {
                HStack(spacing: KM.Space.xs) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Text("校验通过 · 无错误、无警告")
                        .font(KM.TypeScale.label(.medium))
                        .foregroundStyle(palette.inkPrimary)
                }
            } else {
                VStack(alignment: .leading, spacing: KM.Space.xs) {
                    ForEach(Array(allDiags.enumerated()), id: \.offset) { _, diag in
                        HStack(alignment: .top, spacing: KM.Space.xs) {
                            Text(diag.severity == .error ? "ERROR" : "WARN")
                                .font(KM.TypeScale.micro(.bold, mono: true))
                                .foregroundStyle(diag.severity == .error ? palette.warning : palette.inkMuted)
                                .frame(width: 42, alignment: .leading)
                            Text(diag.formattedSummary)
                                .font(KM.TypeScale.caption(.regular, mono: true))
                                .foregroundStyle(palette.inkPrimary)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Incremental JSON Diff Preview

    private var patchPreviewCard: some View {
        let preview = viewModel.patchJSONPreview

        return KMSectionCard(
            title: "增量配置源码预览",
            subtitle: "即刻展示按 builtin:default 最小增量差分生成的 config.jsonc 内容（自定义虚拟键盘格与网格拓扑均自动无损保留）。",
            palette: palette,
            headerAccessory: {
                Button(viewModel.copiedPatchToast ? "已复制" : "复制源码") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(preview, forType: .string)
                    let vm = viewModel
                    vm.copiedPatchToast = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak vm] in
                        vm?.copiedPatchToast = false
                    }
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
            }
        ) {
            KMScrollView(palette: palette) {
                Text(preview)
                    .font(KM.TypeScale.caption(.regular, mono: true))
                    .foregroundStyle(palette.inkPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(KM.Space.sm)
            }
            .frame(minHeight: 160, maxHeight: 280)
            .background(
                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                    .fill(palette.canvas)
                    .overlay(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                    )
            )
        }
    }
}
