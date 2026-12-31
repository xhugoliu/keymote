import AppKit
import KeymoteCore
import SwiftUI

struct ConfigAndSecurityTabView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let palette: KM.PopoverPalette

    var body: some View {
        VStack(spacing: 0) {
            KMPageHeader(
                title: L10n.tr("configTab.title"),
                subtitle: L10n.tr("configTab.subtitle"),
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
        .alert(L10n.tr("configTab.resetAlertTitle"), isPresented: $viewModel.showResetConfirm) {
            Button(L10n.tr("layersTab.cancel"), role: .cancel) {}
            Button(L10n.tr("configTab.resetAlertConfirm"), role: .destructive) {
                viewModel.resetToBuiltinDefault()
            }
        } message: {
            Text(L10n.tr("configTab.resetAlertMessage"))
        }
    }

    // MARK: - 1. File Location & Actions

    private var fileAndActionsCard: some View {
        let cfg = viewModel.snapshot.config

        return KMSectionCard(
            title: L10n.tr("configTab.file.title"),
            badge: cfg.shortStatusTag,
            subtitle: L10n.tr("configTab.file.subtitle"),
            palette: palette
        ) {
            VStack(alignment: .leading, spacing: KM.Space.sm) {
                HStack(spacing: KM.Space.sm) {
                    Text(L10n.tr("configTab.file.path"))
                        .font(KM.TypeScale.caption(.medium, mono: true))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: 52, alignment: .leading)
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
                        Text(L10n.tr("configTab.file.backup"))
                            .font(KM.TypeScale.caption(.medium, mono: true))
                            .foregroundStyle(palette.inkMuted)
                            .frame(width: 52, alignment: .leading)
                        Text(bakURL.path)
                            .font(KM.TypeScale.caption(.regular, mono: true))
                            .foregroundStyle(palette.inkSecondary)
                            .textSelection(.enabled)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                HStack(spacing: KM.Space.xs) {
                    Button(L10n.tr("configTab.file.openEditor")) {
                        viewModel.appViewModel.openConfigFile()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button(L10n.tr("configTab.file.revealFinder")) {
                        viewModel.appViewModel.revealConfigInFinder()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button(L10n.tr("configTab.file.reloadDisk")) {
                        viewModel.appViewModel.reloadConfigFromDisk()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button(viewModel.appViewModel.copiedToast ? L10n.tr("configTab.file.copiedFull") : L10n.tr("configTab.file.copyFull")) {
                        viewModel.appViewModel.copyEffectiveConfigJSON()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Spacer()

                    Button(L10n.tr("configTab.file.resetDefaults")) {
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
            title: L10n.tr("configTab.security.title"),
            badge: "runCommand",
            subtitle: L10n.tr("configTab.security.subtitle"),
            palette: palette
        ) {
            VStack(alignment: .leading, spacing: KM.Space.sm) {
                HStack {
                    Text(L10n.tr("configTab.security.allowToggle"))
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
                    Text(L10n.tr("configTab.security.none"))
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
            title: L10n.tr("configTab.diag.title"),
            subtitle: L10n.tr("configTab.diag.subtitle"),
            palette: palette
        ) {
            if allDiags.isEmpty {
                HStack(spacing: KM.Space.xs) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                    Text(L10n.tr("configTab.diag.ok"))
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
            title: L10n.tr("configTab.patch.title"),
            subtitle: L10n.tr("configTab.patch.subtitle"),
            palette: palette,
            headerAccessory: {
                Button(viewModel.copiedPatchToast ? L10n.tr("configTab.patch.copied") : L10n.tr("configTab.patch.copy")) {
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
