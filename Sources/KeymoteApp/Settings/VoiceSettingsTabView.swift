import KeymoteCore
import KeymoteMac
import SwiftUI

struct VoiceSettingsTabView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let palette: KM.PopoverPalette

    var body: some View {
        VStack(spacing: 0) {
            KMPageHeader(
                title: L10n.tr("voiceTab.title"),
                subtitle: L10n.tr("voiceTab.subtitle"),
                palette: palette
            )

            KMScrollView(palette: palette) {
                VStack(alignment: .leading, spacing: KM.Space.lg) {
                    runtimeMicCard
                    voiceHotkeyWizardCard
                    staticTimingCard
                }
                .padding(.horizontal, KM.Space.xl)
                .padding(.vertical, KM.Space.lg)
            }
        }
        .onAppear {
            syncWizardFromCurrentBaseLayer()
        }
    }

    // MARK: - 1. Runtime Voice Mic Controls

    private var runtimeMicCard: some View {
        let snap = viewModel.snapshot
        let voice = snap.voice
        let selected = voice.config.selectedSource
        let options: [String] = ["system", "remote"] + voice.physicalInputs.map { "device:\($0.uid)" }

        return KMSectionCard(
            title: L10n.tr("voiceTab.runtime.title"),
            badge: L10n.tr("voiceTab.runtime.badge"),
            subtitle: L10n.tr("voiceTab.runtime.subtitle"),
            palette: palette
        ) {
            VStack(alignment: .leading, spacing: KM.Space.sm) {
                KMFormRow(label: L10n.tr("voiceTab.runtime.source"), palette: palette, labelWidth: 96) {
                    Menu {
                        ForEach(options, id: \.self) { id in
                            Button {
                                if id == "system" {
                                    viewModel.appViewModel.selectVoiceMicSource(.systemDefault)
                                } else if id == "remote" {
                                    viewModel.appViewModel.selectVoiceMicSource(.remoteMic)
                                } else if id.hasPrefix("device:") {
                                    let uid = String(id.dropFirst("device:".count))
                                    let name = voice.physicalInputs.first(where: { $0.uid == uid })?.name ?? uid
                                    viewModel.appViewModel.selectVoiceMicSource(.audioDevice(uid: uid, name: name))
                                }
                            } label: {
                                if id == "remote", let img = RC003IconLibrary.templateImage(for: .voice, size: 13) {
                                    Image(nsImage: img)
                                }
                                Text(voiceSourceTitle(id: id, voice: voice))
                            }
                        }
                    } label: {
                        HStack(spacing: KM.Space.xs) {
                            if selected.isRemoteMic {
                                RC003KeyIcon(key: .voice, size: 13)
                                    .foregroundStyle(palette.inkPrimary)
                            } else {
                                Image(systemName: "mic")
                                    .font(KM.TypeScale.caption(.medium))
                                    .foregroundStyle(palette.inkSecondary)
                            }

                            Text(voiceSourceTitle(id: selected.stableID, voice: voice))
                                .font(KM.TypeScale.label(.medium))
                                .foregroundStyle(palette.inkPrimary)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            Spacer(minLength: KM.Space.xs)

                            Image(systemName: "chevron.up.chevron.down")
                                .font(KM.TypeScale.micro(.semibold))
                                .foregroundStyle(palette.inkMuted)
                        }
                        .padding(.horizontal, KM.Space.sm)
                        .frame(height: KM.Layout.settingsControlHeight)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                .fill(palette.surfaceRaised)
                                .overlay(
                                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                        .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                                )
                        )
                        .contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .frame(maxWidth: 340)
                }

                if selected != .systemDefault {
                    KMFormRow(label: L10n.tr("voiceTab.runtime.routing"), palette: palette, labelWidth: 96) {
                        KMSegmentedControl(
                            options: VoiceMicRoutingMode.allCases,
                            selection: Binding<VoiceMicRoutingMode>(
                                get: { voice.config.routingMode },
                                set: { viewModel.appViewModel.setVoiceRoutingMode($0) }
                            ),
                            palette: palette,
                            title: \.displayName
                        )
                        .frame(maxWidth: 340)
                    }
                }

                if selected.isRemoteMic {
                    KMFormRow(label: L10n.tr("voiceTab.runtime.gain"), palette: palette, labelWidth: 96) {
                        HStack(spacing: KM.Space.sm) {
                            Slider(
                                value: Binding<Double>(
                                    get: { Double(voice.config.remoteMicGainPercent) },
                                    set: { viewModel.appViewModel.setRemoteMicGainPercent(Int(($0 / 25.0).rounded()) * 25) }
                                ),
                                in: 50...400
                            )
                            .frame(maxWidth: 260)

                            Text("\(voice.config.remoteMicGainPercent)%")
                                .font(KM.TypeScale.caption(.semibold, mono: true))
                                .foregroundStyle(palette.inkPrimary)
                                .frame(width: 44, alignment: .trailing)
                        }
                    }

                    KMFormRow(label: L10n.tr("voiceTab.runtime.bleAndDriver"), palette: palette, labelWidth: 96) {
                        HStack(spacing: KM.Space.sm) {
                            Text(L10n.tr("voiceTab.runtime.bleLabel", voice.bleState.shortLabel))
                                .font(KM.TypeScale.caption(.regular, mono: true))
                                .foregroundStyle(palette.inkSecondary)

                            if let vmic = voice.activeVirtualMic {
                                Text(L10n.tr("voiceTab.runtime.channelLabel", vmic.name))
                                    .font(KM.TypeScale.caption(.regular, mono: true))
                                    .foregroundStyle(palette.inkSecondary)
                            } else {
                                Text(L10n.tr("voiceTab.runtime.noDriver"))
                                    .font(KM.TypeScale.caption(.regular, mono: true))
                                    .foregroundStyle(palette.warning)
                            }

                            Spacer()

                            if snap.permissions.bluetooth != .authorized || voice.bleState == .unauthorized {
                                Button(L10n.tr("voiceTab.runtime.authBT")) {
                                    if snap.permissions.bluetooth == .denied || snap.permissions.bluetooth == .restricted {
                                        Permissions.openSystemSettings(.bluetooth)
                                    } else {
                                        viewModel.appViewModel.requestBluetoothAudio()
                                    }
                                }
                                .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                            }

                            if voice.activeVirtualMic == nil || voice.activeVirtualMic?.isKeymoteVirtualMic == false {
                                Button(viewModel.appViewModel.copiedDriverInstallToast ? L10n.tr("voiceTab.runtime.copiedCmd") : L10n.tr("voiceTab.runtime.copyInstallCmd")) {
                                    viewModel.appViewModel.copyDriverInstallCommand()
                                }
                                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 2. Voice Hotkey Wizard

    private var voiceHotkeyWizardCard: some View {
        let layerCount = viewModel.draft.keymap.layers.count

        return KMSectionCard(
            title: L10n.tr("voiceTab.wizard.title"),
            badge: L10n.tr("voiceTab.wizard.badge", layerCount),
            subtitle: L10n.tr("voiceTab.wizard.subtitle"),
            palette: palette,
            headerAccessory: {
                RC003KeyIcon(key: .voice, size: 14)
                    .foregroundStyle(palette.inkPrimary)
                    .frame(width: KM.Layout.settingsIconButtonSize, height: KM.Layout.settingsIconButtonSize)
                    .background(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .fill(palette.canvas)
                            .overlay(
                                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                    .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                            )
                    )
            }
        ) {
            VStack(alignment: .leading, spacing: KM.Space.md) {
                HStack(spacing: KM.Space.xs) {
                    Text(L10n.tr("voiceTab.wizard.presets"))
                        .font(KM.TypeScale.caption(.medium))
                        .foregroundStyle(palette.inkSecondary)

                    Button(L10n.tr("voiceTab.wizard.presetDictation")) {
                        viewModel.wizardToggleChord = KeyChord(modifiers: [.fn], key: nil)
                        viewModel.wizardToggleTapCount = 2
                        viewModel.wizardPTTChord = KeyChord(modifiers: [.fn], key: nil)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button(L10n.tr("voiceTab.wizard.presetLRMods")) {
                        viewModel.wizardToggleChord = KeyChord(modifiers: [.leftControl, .leftShift, .leftCommand], key: nil)
                        viewModel.wizardToggleTapCount = 1
                        viewModel.wizardPTTChord = KeyChord(modifiers: [.rightControl, .rightShift, .rightCommand], key: nil)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button(L10n.tr("voiceTab.wizard.presetOptSpace")) {
                        viewModel.wizardToggleChord = KeyChord(modifiers: [.leftOption], key: .space)
                        viewModel.wizardToggleTapCount = 1
                        viewModel.wizardPTTChord = KeyChord(modifiers: [.rightOption], key: .space)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                }

                HStack(alignment: .top, spacing: KM.Space.md) {
                    VStack(alignment: .leading, spacing: KM.Space.xs) {
                        Text(L10n.tr("voiceTab.wizard.tapTitle"))
                            .font(KM.TypeScale.caption(.semibold))
                            .foregroundStyle(palette.inkPrimary)

                        KeyChordRecorderView(
                            chord: $viewModel.wizardToggleChord,
                            palette: palette,
                            allowModifierOnly: true,
                            onRecordingStateChanged: { viewModel.setShortcutRecordingActive($0) }
                        )

                        KMSegmentedControl(
                            options: [1, 2, 3],
                            selection: $viewModel.wizardToggleTapCount,
                            palette: palette
                        ) { count in
                            switch count {
                            case 1: return L10n.tr("actionEditor.tapCount.1")
                            case 2: return L10n.tr("actionEditor.tapCount.2")
                            default: return L10n.tr("actionEditor.tapCount.3")
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    VStack(alignment: .leading, spacing: KM.Space.xs) {
                        Text(L10n.tr("voiceTab.wizard.holdTitle"))
                            .font(KM.TypeScale.caption(.semibold))
                            .foregroundStyle(palette.inkPrimary)

                        KeyChordRecorderView(
                            chord: $viewModel.wizardPTTChord,
                            palette: palette,
                            allowModifierOnly: true,
                            onRecordingStateChanged: { viewModel.setShortcutRecordingActive($0) }
                        )

                        KMCheckboxRow(
                            title: L10n.tr("voiceTab.wizard.doubleTapMic"),
                            isOn: $viewModel.wizardDoubleTapCyclesMic,
                            palette: palette,
                            font: KM.TypeScale.caption(.regular)
                        )
                        .padding(.top, KM.Space.xxs)
                    }
                    .frame(maxWidth: .infinity)
                }

                HStack {
                    if viewModel.wizardAppliedFlash {
                        Text(L10n.tr("voiceTab.wizard.synced", layerCount))
                            .font(KM.TypeScale.caption(.medium, mono: true))
                            .foregroundStyle(palette.inkPrimary)
                    }
                    Spacer()
                    Button(L10n.tr("voiceTab.wizard.applyAll", layerCount)) {
                        let behavior = KeyBehavior(
                            tap: .voiceToggle(viewModel.wizardToggleChord, tapCount: viewModel.wizardToggleTapCount),
                            doubleTap: viewModel.wizardDoubleTapCyclesMic ? .cycleVoiceMicSource : nil,
                            hold: .continuous(.voicePushToTalk(viewModel.wizardPTTChord)),
                            timing: TimingOverride(holdMs: 220, doubleTapWindowMs: 200)
                        )
                        viewModel.mutate { profile in
                            profile.applyVoiceKeyBindingToAllLayers(behavior)
                        }
                        let vm = viewModel
                        vm.wizardAppliedFlash = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak vm] in
                            vm?.wizardAppliedFlash = false
                        }
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, prominent: true))
                }
            }
        }
    }

    // MARK: - 3. Static Voice Timing Config

    private var staticTimingCard: some View {
        let vt = viewModel.draft.voiceTiming

        return KMSectionCard(
            title: L10n.tr("voiceTab.timing.title"),
            badge: L10n.tr("voiceTab.timing.badge"),
            subtitle: L10n.tr("voiceTab.timing.subtitle"),
            palette: palette,
            headerAccessory: {
                Button(L10n.tr("gesturesTab.restoreDefault")) {
                    viewModel.mutate { $0.voiceTiming = .default }
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .disabled(vt == .default)
            }
        ) {
            VStack(alignment: .leading, spacing: KM.Space.md) {
                KMCheckboxRow(
                    title: L10n.tr("voiceTab.timing.fallback"),
                    isOn: Binding<Bool>(
                        get: { vt.fallbackToSystemWhenUnavailable },
                        set: { enabled in viewModel.mutate { $0.voiceTiming.fallbackToSystemWhenUnavailable = enabled } }
                    ),
                    palette: palette,
                    font: KM.TypeScale.label(.regular)
                )

                HStack(spacing: KM.Space.lg) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.tr("voiceTab.timing.commitGrace"))
                            .font(KM.TypeScale.caption(.medium))
                            .foregroundStyle(palette.inkSecondary)
                        KMStepperPill(
                            value: Binding<Int>(
                                get: { vt.commitGraceMs },
                                set: { val in viewModel.mutate(coalesceKey: "voice.commitGrace") { $0.voiceTiming.commitGraceMs = val } }
                            ),
                            range: 0...2000,
                            step: 25,
                            unit: "ms",
                            palette: palette
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.tr("voiceTab.timing.drainTimeout"))
                            .font(KM.TypeScale.caption(.medium))
                            .foregroundStyle(palette.inkSecondary)
                        KMStepperPill(
                            value: Binding<Int>(
                                get: { vt.drainTimeoutMs },
                                set: { val in viewModel.mutate(coalesceKey: "voice.drainTimeout") { $0.voiceTiming.drainTimeoutMs = val } }
                            ),
                            range: 50...2000,
                            step: 25,
                            unit: "ms",
                            palette: palette
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.tr("voiceTab.timing.preRollMax"))
                            .font(KM.TypeScale.caption(.medium))
                            .foregroundStyle(palette.inkSecondary)
                        KMStepperPill(
                            value: Binding<Int>(
                                get: { vt.preRollMaxMs },
                                set: { val in viewModel.mutate(coalesceKey: "voice.preRollMax") { $0.voiceTiming.preRollMaxMs = val } }
                            ),
                            range: 200...5000,
                            step: 100,
                            unit: "ms",
                            palette: palette
                        )
                    }
                }
            }
        }
    }

    private func syncWizardFromCurrentBaseLayer() {
        guard let voiceBinding = viewModel.draft.keymap.baseLayer.bindings[.voice] else { return }
        if case .os(.voiceToggle(let chord, let count)) = voiceBinding.tap {
            viewModel.wizardToggleChord = chord
            viewModel.wizardToggleTapCount = count
        }
        if case .continuous(.voicePushToTalk(let chord)) = voiceBinding.hold {
            viewModel.wizardPTTChord = chord
        }
        viewModel.wizardDoubleTapCyclesMic = (voiceBinding.doubleTap == .os(.cycleVoiceMicSource))
    }

    private func voiceSourceTitle(id: String, voice: VoiceSessionSnapshot) -> String {
        if id == "system" { return voice.formattedSourceLabel(.systemDefault) }
        if id == "remote" { return remoteMicTitle(voice) }
        let uid = String(id.dropFirst("device:".count))
        if let dev = voice.physicalInputs.first(where: { $0.uid == uid }) {
            return "\(dev.name) · \(dev.transport.shortLabel)"
        }
        return uid
    }

    private func remoteMicTitle(_ voice: VoiceSessionSnapshot) -> String {
        if let vmic = voice.activeVirtualMic {
            return vmic.isKeymoteVirtualMic
                ? L10n.tr("voiceTab.runtime.remoteTitleNative")
                : L10n.tr("voiceTab.runtime.remoteTitleVia", vmic.name)
        }
        return L10n.tr("voiceTab.runtime.remoteTitleNeedDriver")
    }
}
