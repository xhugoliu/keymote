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
        .onChange(of: viewModel.selectedTab) { _, _ in
            viewModel.syncKeyCaptureHandler()
        }
    }

    // MARK: - Left Sidebar

    private var sidebar: some View {
        let snap = viewModel.snapshot
        let connected = snap.device != nil
        let hasConfigIssues = !viewModel.validationErrors.isEmpty || !viewModel.validationWarnings.isEmpty || snap.config.hasLoadErrors

        return VStack(alignment: .leading, spacing: 0) {
            // Traffic-light clearance + horizontal App Icon (56pt, optically aligned with nav rail)
            HStack(alignment: .center, spacing: KM.Space.xxs) {
                KeymoteAppIconView(size: 56)

                VStack(alignment: .leading, spacing: KM.Space.xxxs) {
                    HStack(spacing: KM.Space.xs) {
                        Text("Keymote")
                            .font(KM.TypeScale.title(.semibold))
                            .tracking(-0.2)
                            .foregroundStyle(palette.inkPrimary)
                        Circle()
                            .fill(connected ? palette.inkPrimary : Color.clear)
                            .overlay(
                                Circle()
                                    .strokeBorder(connected ? palette.inkPrimary : palette.lineStrong, lineWidth: KM.Stroke.regular)
                            )
                            .frame(width: KM.Layout.settingsStatusDotSize, height: KM.Layout.settingsStatusDotSize)
                    }

                    Text(deviceSubtitle(snap))
                        .font(KM.TypeScale.micro(.regular, mono: true))
                        .foregroundStyle(palette.inkSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.top, 36)
            .padding(.bottom, KM.Space.md)
            .padding(.leading, KM.Space.xxs)
            .padding(.trailing, KM.Space.sm)

            // Navigation tabs
            VStack(spacing: KM.Space.xxs) {
                ForEach(SettingsTab.allCases) { tab in
                    let selected = viewModel.selectedTab == tab
                    Button {
                        viewModel.selectedTab = tab
                    } label: {
                        HStack(spacing: KM.Space.sm) {
                            Image(systemName: tab.symbolName)
                                .font(KM.TypeScale.body(.medium))
                                .frame(width: KM.Space.lg)
                                .foregroundStyle(selected ? palette.activeInk : palette.inkSecondary)

                            Text(tab.title)
                                .font(KM.TypeScale.body(selected ? .semibold : .medium))
                                .foregroundStyle(selected ? palette.activeInk : palette.inkPrimary)

                            Spacer(minLength: 0)

                            if tab == .configAndSecurity && hasConfigIssues {
                                Circle()
                                    .fill(selected ? palette.activeInk : palette.warning)
                                    .frame(width: KM.Layout.settingsStatusDotSize, height: KM.Layout.settingsStatusDotSize)
                            }
                        }
                        .padding(.horizontal, KM.Space.sm)
                        .padding(.vertical, KM.Space.xs)
                        .background(
                            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                .fill(selected ? palette.activeFill : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, KM.Space.sm)

            Spacer(minLength: 0)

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
                            Text("撤销")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .disabled(!viewModel.canUndo)
                    .opacity(viewModel.canUndo ? 1.0 : 0.45)
                    .help("撤销上一步修改 (⌘Z)")

                    Button {
                        viewModel.redo()
                    } label: {
                        HStack(spacing: KM.Space.xxs) {
                            Image(systemName: "arrow.uturn.forward")
                                .font(KM.TypeScale.caption(.medium))
                            Text("重做")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .disabled(!viewModel.canRedo)
                    .opacity(viewModel.canRedo ? 1.0 : 0.45)
                    .help("重做修改 (⇧⌘Z)")
                }
            }
            .padding(KM.Space.md)
        }
        .frame(width: KM.Layout.settingsSidebarWidth)
        .background(palette.surface)
    }

    // MARK: - Right Content & Contextual Guard Banners

    private var mainContent: some View {
        VStack(spacing: 0) {
            actionableBanners

            Group {
                switch viewModel.selectedTab {
                case .layersAndKeys:
                    LayersAndKeysTabView(viewModel: viewModel, palette: palette)
                case .appRules:
                    AppRulesTabView(viewModel: viewModel, palette: palette)
                case .gesturesAndHUD:
                    GesturesAndHUDTabView(viewModel: viewModel, palette: palette)
                case .voice:
                    VoiceSettingsTabView(viewModel: viewModel, palette: palette)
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
                    text: "磁盘配置文件存在语法错误，已暂停自动保存以免误覆盖手写内容。"
                ) {
                    Button("外部修复") {
                        viewModel.appViewModel.openConfigFile()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button("备份并覆盖写入") {
                        viewModel.confirmOverwriteBrokenFileWithBackup()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                }
            } else if viewModel.autoSaveStatus == .awaitingBackupConsent {
                guardBanner(
                    text: "检测到原配置含手写注释或模板：首次保存将自动备份 config.jsonc.bak 并整理为增量配置。"
                ) {
                    Button("确认备份并自动保存") {
                        viewModel.confirmBackupAndEnableAutoSave()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, prominent: true, compact: true))
                }
            } else if viewModel.autoSaveStatus == .externalConflict {
                guardBanner(
                    text: "检测到 config.jsonc 在外部被修改，当前窗口仍有未落盘变更。"
                ) {
                    Button("载入磁盘新版") {
                        viewModel.adoptExternalProfile()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button("以当前编辑覆盖") {
                        viewModel.overwriteExternalWithDraft()
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                }
            } else if let firstError = viewModel.validationErrors.first {
                guardBanner(
                    text: "校验未通过（\(viewModel.validationErrors.count) 处，暂不写入）：\(firstError.formattedSummary)"
                ) {
                    if viewModel.selectedTab != .configAndSecurity {
                        Button("查看详情") {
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

    private func deviceSubtitle(_ snap: RuntimeStateSnapshot) -> String {
        var parts: [String] = []
        if let dev = snap.device {
            parts.append(dev.modelNumber)
        } else {
            parts.append("未连接")
        }
        if let bat = snap.voice.battery.compactLabel {
            parts.append(bat)
        }
        return parts.joined(separator: " · ")
    }
}
