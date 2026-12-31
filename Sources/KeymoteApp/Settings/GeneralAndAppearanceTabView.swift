import KeymoteCore
import SwiftUI

/// Dedicated 「通用与外观」 tab: live UI language preference & 5-position HUD pill preview.
struct GeneralAndAppearanceTabView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let palette: KM.PopoverPalette

    var body: some View {
        VStack(spacing: 0) {
            KMPageHeader(
                title: L10n.tr("generalTab.title"),
                subtitle: L10n.tr("generalTab.subtitle"),
                palette: palette
            )

            KMScrollView(palette: palette) {
                VStack(alignment: .leading, spacing: KM.Space.lg) {
                    languageCard
                    hudPlacementCard
                    softwareUpdateCard
                }
                .padding(.horizontal, KM.Space.xl)
                .padding(.vertical, KM.Space.lg)
            }
        }
    }

    // MARK: - 1. Interface Language (Runtime UserDefaults Preference)

    private var languageCard: some View {
        let currentPref = viewModel.appViewModel.appLanguage
        let resolved = viewModel.appViewModel.resolvedLanguage
        let statusLine = currentPref == .system
            ? L10n.tr("lang.systemFollowStatus", resolved.nativeDisplayName)
            : L10n.tr("lang.activeStatus", resolved.nativeDisplayName)

        return KMSectionCard(
            title: L10n.tr("lang.sectionTitle"),
            badge: statusLine,
            subtitle: L10n.tr("lang.sectionSubtitle"),
            palette: palette
        ) {
            KMSegmentedControl(
                options: AppLanguage.allCases,
                selection: Binding<AppLanguage>(
                    get: { viewModel.appViewModel.appLanguage },
                    set: { viewModel.appViewModel.setAppLanguage($0) }
                ),
                palette: palette,
                title: \.pickerLabel
            )
            .frame(maxWidth: 360)
        }
    }

    // MARK: - 2. HUD Status Pill Position

    private var hudPlacementCard: some View {
        let currentPos = viewModel.draft.hud.pillPosition

        return KMSectionCard(
            title: L10n.tr("gesturesTab.hud.title"),
            subtitle: L10n.tr("gesturesTab.hud.subtitle"),
            palette: palette
        ) {
            HStack(spacing: KM.Space.lg) {
                ZStack {
                    RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                        .fill(palette.canvas)
                        .overlay(
                            RoundedRectangle(cornerRadius: KM.Radius.md, style: .continuous)
                                .strokeBorder(palette.lineStrong, lineWidth: KM.Stroke.regular)
                        )

                    pillHotspot(.top, alignment: .top, current: currentPos)
                    pillHotspot(.bottom, alignment: .bottom, current: currentPos)
                    pillHotspot(.left, alignment: .leading, current: currentPos)
                    pillHotspot(.right, alignment: .trailing, current: currentPos)
                    pillHotspot(.center, alignment: .center, current: currentPos)
                }
                .frame(width: 240, height: 144)

                VStack(alignment: .leading, spacing: KM.Space.sm) {
                    Text(L10n.tr("gesturesTab.hud.current", currentPos.displayLabel))
                        .font(KM.TypeScale.body(.semibold))
                        .foregroundStyle(palette.inkPrimary)

                    Text(L10n.tr("gesturesTab.hud.idleNote"))
                        .font(KM.TypeScale.caption(.regular))
                        .foregroundStyle(palette.inkSecondary)

                    KMSegmentedControl(
                        options: HUDPillPosition.allCases,
                        selection: Binding<HUDPillPosition>(
                            get: { currentPos },
                            set: { pos in viewModel.mutate { $0.hud.pillPosition = pos } }
                        ),
                        palette: palette,
                        title: \.displayLabel
                    )
                    .frame(maxWidth: 360)
                }
            }
        }
    }

    private func pillHotspot(_ pos: HUDPillPosition, alignment: Alignment, current: HUDPillPosition) -> some View {
        let selected = (pos == current)
        return VStack {
            if alignment == .bottom || alignment == .center { Spacer(minLength: 0) }
            HStack {
                if alignment == .trailing || alignment == .center { Spacer(minLength: 0) }
                Button {
                    viewModel.mutate { $0.hud.pillPosition = pos }
                } label: {
                    Text(pos.displayLabel)
                        .font(KM.TypeScale.micro(selected ? .semibold : .medium))
                        .foregroundStyle(selected ? palette.activeInk : palette.inkSecondary)
                        .padding(.horizontal, KM.Space.sm)
                        .padding(.vertical, KM.Space.xxs)
                        .background(
                            RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                .fill(selected ? palette.activeFill : palette.surfaceRaised)
                                .overlay(
                                    RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                        .strokeBorder(selected ? palette.activeFill : palette.line, lineWidth: KM.Stroke.hairline)
                                )
                        )
                }
                .buttonStyle(.plain)
                if alignment == .leading || alignment == .center { Spacer(minLength: 0) }
            }
            if alignment == .top || alignment == .center { Spacer(minLength: 0) }
        }
        .padding(KM.Space.sm)
    }

    // MARK: - 3. In-App Software Update

    private var softwareUpdateCard: some View {
        let phase = viewModel.appViewModel.updatePhase

        return KMSectionCard(
            title: L10n.tr("update.sectionTitle"),
            badge: "v\(KeymoteVersion.current)",
            subtitle: L10n.tr("update.sectionSubtitle"),
            palette: palette
        ) {
            VStack(alignment: .leading, spacing: KM.Space.md) {
                updateStatusView(phase)

                HStack(spacing: KM.Space.sm) {
                    if let available = phase.availableUpdate {
                        Button(L10n.tr("update.downloadAndInstall", available.version.description)) {
                            viewModel.appViewModel.downloadAndInstallUpdate()
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, prominent: true, compact: true))

                        Button(L10n.tr("update.openReleasePage")) {
                            viewModel.appViewModel.openUpdateReleasePage()
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    } else {
                        Button(L10n.tr("update.checkNow")) {
                            viewModel.appViewModel.checkForUpdates()
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                        .disabled(phase.isBusy)
                        .opacity(phase.isBusy ? 0.5 : 1.0)

                        if case .error = phase {
                            Button(L10n.tr("update.openReleasePage")) {
                                viewModel.appViewModel.openUpdateReleasePage()
                            }
                            .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                        }
                    }

                    Spacer(minLength: 0)
                }

                Rectangle()
                    .fill(palette.line)
                    .frame(height: KM.Stroke.hairline)

                KMCheckboxRow(
                    title: L10n.tr("update.autoCheckOnLaunch"),
                    isOn: Binding<Bool>(
                        get: { viewModel.appViewModel.autoCheckForUpdates },
                        set: { viewModel.appViewModel.setAutoCheckForUpdates($0) }
                    ),
                    palette: palette
                )

                Text(L10n.tr("update.adhocNote"))
                    .font(KM.TypeScale.caption(.regular))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func updateStatusView(_ phase: AppUpdatePhase) -> some View {
        switch phase {
        case .idle:
            Text(L10n.tr("update.status.idle", KeymoteVersion.current))
                .font(KM.TypeScale.body(.regular))
                .foregroundStyle(palette.inkSecondary)

        case .checking:
            HStack(spacing: KM.Space.xs) {
                ProgressView()
                    .controlSize(.small)
                Text(L10n.tr("update.status.checking"))
                    .font(KM.TypeScale.body(.regular))
                    .foregroundStyle(palette.inkSecondary)
            }

        case .upToDate:
            HStack(spacing: KM.Space.xs) {
                Image(systemName: "checkmark.circle")
                    .font(KM.TypeScale.body(.medium))
                    .foregroundStyle(palette.inkPrimary)
                Text(L10n.tr("update.status.upToDate", KeymoteVersion.current))
                    .font(KM.TypeScale.body(.medium))
                    .foregroundStyle(palette.inkPrimary)
            }

        case .available(let update):
            HStack(spacing: KM.Space.xs) {
                Circle()
                    .fill(palette.activeFill)
                    .frame(width: 6, height: 6)
                Text(L10n.tr("update.status.available", update.version.description))
                    .font(KM.TypeScale.body(.semibold))
                    .foregroundStyle(palette.inkPrimary)
            }

        case .downloading(let version, let progress):
            VStack(alignment: .leading, spacing: KM.Space.xs) {
                HStack {
                    Text(L10n.tr("update.status.downloading", version))
                        .font(KM.TypeScale.body(.medium))
                        .foregroundStyle(palette.inkPrimary)
                    Spacer()
                    if let progress {
                        Text("\(Int((progress * 100).rounded()))%")
                            .font(KM.TypeScale.caption(.semibold, mono: true))
                            .foregroundStyle(palette.inkSecondary)
                    }
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.canvas)
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                            )
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.activeFill)
                            .frame(width: max(6, geo.size.width * CGFloat(progress ?? 0.25)))
                    }
                }
                .frame(height: 6)
                .frame(maxWidth: 360)
            }

        case .verifying(let version):
            HStack(spacing: KM.Space.xs) {
                ProgressView()
                    .controlSize(.small)
                Text(L10n.tr("update.status.verifying", version))
                    .font(KM.TypeScale.body(.medium))
                    .foregroundStyle(palette.inkPrimary)
            }

        case .installing(let version):
            HStack(spacing: KM.Space.xs) {
                ProgressView()
                    .controlSize(.small)
                Text(L10n.tr("update.status.installing", version))
                    .font(KM.TypeScale.body(.medium))
                    .foregroundStyle(palette.inkPrimary)
            }

        case .error(let stage, let message):
            VStack(alignment: .leading, spacing: KM.Space.xxxs) {
                Text(stage == .check ? L10n.tr("update.status.checkFailed") : L10n.tr("update.status.installFailed"))
                    .font(KM.TypeScale.body(.medium))
                    .foregroundStyle(palette.warning)
                if !message.isEmpty {
                    Text(message)
                        .font(KM.TypeScale.caption(.regular, mono: true))
                        .foregroundStyle(palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
