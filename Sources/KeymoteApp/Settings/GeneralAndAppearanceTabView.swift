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
}
