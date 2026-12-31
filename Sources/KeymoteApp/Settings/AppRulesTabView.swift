import AppKit
import KeymoteCore
import SwiftUI

struct AppRulesTabView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let palette: KM.PopoverPalette

    var body: some View {
        let rules = viewModel.draft.keymap.appRules
        let availableLayers = viewModel.draft.keymap.allOrderedLayerIDs.compactMap { viewModel.draft.keymap.layers[$0] }

        VStack(spacing: 0) {
            KMPageHeader(
                title: L10n.tr("appRulesTab.title"),
                subtitle: L10n.tr("appRulesTab.subtitle"),
                palette: palette
            ) {
                Button(L10n.tr("appRulesTab.restoreBuiltin")) {
                    restoreBuiltinAppRules()
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .fixedSize()

                Button(L10n.tr("appRulesTab.addRule")) {
                    addNewRule(defaultLayerID: availableLayers.first?.id ?? viewModel.draft.keymap.baseLayerID)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, prominent: true, compact: true))
                .fixedSize()
            }

            KMScrollView(palette: palette) {
                VStack(alignment: .leading, spacing: KM.Space.md) {
                    if rules.isEmpty {
                        VStack(spacing: KM.Space.sm) {
                            Text(L10n.tr("appRulesTab.emptyTitle"))
                                .font(KM.TypeScale.body(.medium))
                                .foregroundStyle(palette.inkPrimary)
                            Text(L10n.tr("appRulesTab.emptySubtitle"))
                                .font(KM.TypeScale.caption(.regular))
                                .foregroundStyle(palette.inkSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(KM.Space.xl)
                        .background(
                            RoundedRectangle(cornerRadius: KM.Layout.settingsCardOuterRadius, style: .continuous)
                                .fill(palette.surface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: KM.Layout.settingsCardOuterRadius, style: .continuous)
                                        .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                                )
                        )
                    } else {
                        ForEach(Array(rules.enumerated()), id: \.offset) { idx, rule in
                            ruleCard(index: idx, total: rules.count, rule: rule, availableLayers: availableLayers)
                        }
                    }
                }
                .padding(.horizontal, KM.Space.xl)
                .padding(.vertical, KM.Space.lg)
            }
        }
    }

    @ViewBuilder
    private func ruleCard(index: Int, total: Int, rule: AppLayerRule, availableLayers: [Layer]) -> some View {
        let runningApps = Self.runningRegularApps()
        let layerIDs = availableLayers.map(\.id)

        VStack(alignment: .leading, spacing: KM.Space.sm) {
            HStack(spacing: KM.Space.sm) {
                Text("#\(index + 1)")
                    .font(KM.TypeScale.caption(.semibold, mono: true))
                    .foregroundStyle(palette.inkMuted)
                    .frame(width: 24, alignment: .leading)

                Text(L10n.tr("appRulesTab.targetLayer"))
                    .font(KM.TypeScale.caption(.medium))
                    .foregroundStyle(palette.inkSecondary)

                KMMenuPicker(
                    options: layerIDs.isEmpty ? [rule.layerID] : layerIDs,
                    selection: Binding<LayerID>(
                        get: { rule.layerID },
                        set: { nextLayer in
                            viewModel.mutate { profile in
                                guard index < profile.keymap.appRules.count else { return }
                                profile.keymap.appRules[index].layerID = nextLayer
                            }
                        }
                    ),
                    palette: palette
                ) { id in
                    if let l = availableLayers.first(where: { $0.id == id }) {
                        let hasDuplicateName = availableLayers.filter { $0.displayName == l.displayName }.count > 1
                        return hasDuplicateName ? "\(l.displayName) (\(l.id.rawValue))" : l.displayName
                    }
                    return id.rawValue
                }
                .frame(width: 190)

                Spacer()

                if index > 0 {
                    Button {
                        viewModel.mutate { $0.keymap.appRules.swapAt(index, index - 1) }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .help(L10n.tr("appRulesTab.moveUpHelp"))
                }

                if index + 1 < total {
                    Button {
                        viewModel.mutate { $0.keymap.appRules.swapAt(index, index + 1) }
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .help(L10n.tr("appRulesTab.moveDownHelp"))
                }

                Button {
                    viewModel.mutate { profile in
                        guard index < profile.keymap.appRules.count else { return }
                        profile.keymap.appRules.remove(at: index)
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                .help(L10n.tr("appRulesTab.deleteHelp"))
            }

            Rectangle()
                .fill(palette.line)
                .frame(height: KM.Stroke.hairline)

            if rule.bundleIDs.isEmpty {
                Text(L10n.tr("appRulesTab.needOneApp"))
                    .font(KM.TypeScale.caption(.regular))
                    .foregroundStyle(palette.warning)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: KM.Space.xs)],
                    alignment: .leading,
                    spacing: KM.Space.xs
                ) {
                    ForEach(rule.bundleIDs, id: \.self) { bundleID in
                        appChip(bundleID: bundleID) {
                            viewModel.mutate { profile in
                                guard index < profile.keymap.appRules.count else { return }
                                profile.keymap.appRules[index].bundleIDs.removeAll { $0 == bundleID }
                            }
                        }
                    }
                }
            }

            HStack(spacing: KM.Space.xs) {
                Menu {
                    if runningApps.isEmpty {
                        Button(L10n.tr("appRulesTab.noRunningApps")) {}.disabled(true)
                    } else {
                        ForEach(runningApps, id: \.bundleID) { app in
                            Button("\(app.name)  (\(app.bundleID))") {
                                appendBundleID(app.bundleID, toRuleAt: index)
                            }
                            .disabled(rule.bundleIDs.contains(app.bundleID))
                        }
                    }
                } label: {
                    Text(L10n.tr("appRulesTab.pickRunning"))
                        .font(KM.TypeScale.caption(.medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, KM.Space.sm)
                        .frame(height: KM.Layout.settingsControlHeight)
                        .background(
                            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                .fill(palette.surfaceRaised)
                                .overlay(
                                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                        .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                                )
                        )
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()

                Button(L10n.tr("appRulesTab.pickBundle")) {
                    if let picked = pickApplicationBundleID() {
                        appendBundleID(picked, toRuleAt: index)
                    }
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette))
                .fixedSize()

                Spacer(minLength: KM.Space.sm)

                KMTextField(
                    placeholder: L10n.tr("appRulesTab.manualPlaceholder"),
                    text: Binding<String>(
                        get: { viewModel.manualBundleInputs[index] ?? "" },
                        set: { viewModel.manualBundleInputs[index] = $0 }
                    ),
                    palette: palette,
                    mono: true,
                    onSubmit: { submitManualBundleID(forRuleAt: index) }
                )
                .frame(width: 210)

                Button(L10n.tr("appRulesTab.add")) {
                    submitManualBundleID(forRuleAt: index)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette))
                .disabled((viewModel.manualBundleInputs[index] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .fixedSize()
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

    private func appChip(bundleID: String, onRemove: @escaping () -> Void) -> some View {
        let info = Self.resolveAppDisplay(bundleID: bundleID)
        return HStack(spacing: KM.Space.xs) {
            if let icon = info.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 16, height: 16)
            } else {
                Image(systemName: "app")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.inkMuted)
                    .frame(width: 16, height: 16)
            }

            VStack(alignment: .leading, spacing: 0) {
                Text(info.name)
                    .font(KM.TypeScale.caption(.medium))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
                Text(bundleID)
                    .font(KM.TypeScale.micro(.regular, mono: true))
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 0)

            Button {
                onRemove()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(palette.inkMuted)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, KM.Space.sm)
        .padding(.vertical, KM.Space.xs)
        .background(
            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                .fill(palette.surfaceRaised)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                        .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                )
        )
    }

    private func appendBundleID(_ bundleID: String, toRuleAt index: Int) {
        let clean = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        viewModel.mutate { profile in
            guard index < profile.keymap.appRules.count else { return }
            if !profile.keymap.appRules[index].bundleIDs.contains(clean) {
                profile.keymap.appRules[index].bundleIDs.append(clean)
            }
        }
    }

    private func submitManualBundleID(forRuleAt index: Int) {
        let raw = (viewModel.manualBundleInputs[index] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        appendBundleID(raw, toRuleAt: index)
        viewModel.manualBundleInputs[index] = ""
    }

    private func addNewRule(defaultLayerID: LayerID) {
        let initialBundle = viewModel.snapshot.frontmostBundleID ?? "com.apple.Notes"
        viewModel.mutate { profile in
            profile.keymap.appRules.insert(
                AppLayerRule(bundleIDs: [initialBundle], layerID: defaultLayerID),
                at: 0
            )
        }
    }

    private func restoreBuiltinAppRules() {
        viewModel.mutate { profile in
            let validDefaults = DefaultKeymap.defaultAppRules.filter { profile.keymap.layers[$0.layerID] != nil }
            profile.keymap.appRules = validDefaults
        }
    }

    private struct RunningAppItem {
        let name: String
        let bundleID: String
    }

    private static func runningRegularApps() -> [RunningAppItem] {
        let own = Bundle.main.bundleIdentifier ?? "com.xhugoliu.keymote"
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> RunningAppItem? in
                guard let id = app.bundleIdentifier, !id.isEmpty, id != own, seen.insert(id).inserted else { return nil }
                return RunningAppItem(name: app.localizedName ?? id, bundleID: id)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func resolveAppDisplay(bundleID: String) -> (name: String, icon: NSImage?) {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let icon = NSWorkspace.shared.icon(forFile: appURL.path)
            let name = FileManager.default.displayName(atPath: appURL.path)
                .replacingOccurrences(of: ".app", with: "")
            return (name, icon)
        }
        let fallback = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        return (fallback, nil)
    }
}
