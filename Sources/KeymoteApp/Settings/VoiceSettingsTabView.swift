import KeymoteCore
import KeymoteMac
import SwiftUI

struct VoiceSettingsTabView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let palette: KM.PopoverPalette

    var body: some View {
        VStack(spacing: 0) {
            KMPageHeader(
                title: "语音",
                subtitle: "管理多源麦克风路由、全层语音快捷键向导与 ATVV 语音会话时序。",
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
            title: "语音麦克风源与路由",
            badge: "运行态 · 即时生效",
            subtitle: "在耳机/桌面麦克风与 RC003 遥控器无线麦之间自由切换，不污染日常通话默认麦。",
            palette: palette
        ) {
            VStack(alignment: .leading, spacing: KM.Space.sm) {
                KMFormRow(label: "当前麦源", palette: palette, labelWidth: 88) {
                    KMMenuPicker(
                        options: options,
                        selection: Binding<String>(
                            get: { selected.stableID },
                            set: { id in
                                if id == "system" {
                                    viewModel.appViewModel.selectVoiceMicSource(.systemDefault)
                                } else if id == "remote" {
                                    viewModel.appViewModel.selectVoiceMicSource(.remoteMic)
                                } else if id.hasPrefix("device:") {
                                    let uid = String(id.dropFirst("device:".count))
                                    let name = voice.physicalInputs.first(where: { $0.uid == uid })?.name ?? uid
                                    viewModel.appViewModel.selectVoiceMicSource(.audioDevice(uid: uid, name: name))
                                }
                            }
                        ),
                        palette: palette,
                        leadingIcon: selected.isRemoteMic ? "mic.fill" : "mic"
                    ) { id in
                        if id == "system" { return voice.formattedSourceLabel(.systemDefault) }
                        if id == "remote" { return remoteMicTitle(voice) }
                        let uid = String(id.dropFirst("device:".count))
                        if let dev = voice.physicalInputs.first(where: { $0.uid == uid }) {
                            return "\(dev.name) · \(dev.transport.shortLabel)"
                        }
                        return uid
                    }
                    .frame(maxWidth: 340)
                }

                if selected != .systemDefault {
                    KMFormRow(label: "路由模式", palette: palette, labelWidth: 88) {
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
                    KMFormRow(label: "遥控器增益", palette: palette, labelWidth: 88) {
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

                    KMFormRow(label: "蓝牙与虚拟麦", palette: palette, labelWidth: 88) {
                        HStack(spacing: KM.Space.sm) {
                            Text("蓝牙：\(voice.bleState.shortLabel)")
                                .font(KM.TypeScale.caption(.regular, mono: true))
                                .foregroundStyle(palette.inkSecondary)

                            if let vmic = voice.activeVirtualMic {
                                Text("· 通道：\(vmic.name)")
                                    .font(KM.TypeScale.caption(.regular, mono: true))
                                    .foregroundStyle(palette.inkSecondary)
                            } else {
                                Text("· 未检测到虚拟麦驱动")
                                    .font(KM.TypeScale.caption(.regular, mono: true))
                                    .foregroundStyle(palette.warning)
                            }

                            Spacer()

                            if snap.permissions.bluetooth != .authorized || voice.bleState == .unauthorized {
                                Button("授权蓝牙") {
                                    if snap.permissions.bluetooth == .denied || snap.permissions.bluetooth == .restricted {
                                        Permissions.openSystemSettings(.bluetooth)
                                    } else {
                                        viewModel.appViewModel.requestBluetoothAudio()
                                    }
                                }
                                .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                            }

                            if voice.activeVirtualMic == nil || voice.activeVirtualMic?.isKeymoteVirtualMic == false {
                                Button(viewModel.appViewModel.copiedDriverInstallToast ? "已复制命令" : "复制安装命令") {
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
            title: "全层语音快捷键向导",
            badge: "批量同步 \(layerCount) 个层",
            subtitle: "无需逐层重复修改：选择或录制第三方语音输入法热键，一键应用到所有层的语音键。",
            palette: palette
        ) {
            VStack(alignment: .leading, spacing: KM.Space.md) {
                HStack(spacing: KM.Space.xs) {
                    Text("快速预设")
                        .font(KM.TypeScale.caption(.medium))
                        .foregroundStyle(palette.inkSecondary)

                    Button("原生听写 / 微信默认 (fn×2 · fn)") {
                        viewModel.wizardToggleChord = KeyChord(modifiers: [.fn], key: nil)
                        viewModel.wizardToggleTapCount = 2
                        viewModel.wizardPTTChord = KeyChord(modifiers: [.fn], key: nil)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button("纯修饰左右区分 (左⌃⇧⌘ · 右⌃⇧⌘)") {
                        viewModel.wizardToggleChord = KeyChord(modifiers: [.leftControl, .leftShift, .leftCommand], key: nil)
                        viewModel.wizardToggleTapCount = 1
                        viewModel.wizardPTTChord = KeyChord(modifiers: [.rightControl, .rightShift, .rightCommand], key: nil)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                    Button("Option+Space (左⌥Space · 右⌥Space)") {
                        viewModel.wizardToggleChord = KeyChord(modifiers: [.leftOption], key: .space)
                        viewModel.wizardToggleTapCount = 1
                        viewModel.wizardPTTChord = KeyChord(modifiers: [.rightOption], key: .space)
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                }

                HStack(alignment: .top, spacing: KM.Space.md) {
                    VStack(alignment: .leading, spacing: KM.Space.xs) {
                        Text("短按 · 免提语音开关")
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
                            case 1: return "单按 (×1)"
                            case 2: return "双击 (×2)"
                            default: return "三击 (×3)"
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    VStack(alignment: .leading, spacing: KM.Space.xs) {
                        Text("长按 · 按住说话 (PTT)")
                            .font(KM.TypeScale.caption(.semibold))
                            .foregroundStyle(palette.inkPrimary)

                        KeyChordRecorderView(
                            chord: $viewModel.wizardPTTChord,
                            palette: palette,
                            allowModifierOnly: true,
                            onRecordingStateChanged: { viewModel.setShortcutRecordingActive($0) }
                        )

                        KMCheckboxRow(
                            title: "双击语音键循环切换麦克风源",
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
                        Text("已同步至全部 \(layerCount) 个层")
                            .font(KM.TypeScale.caption(.medium, mono: true))
                            .foregroundStyle(palette.inkPrimary)
                    }
                    Spacer()
                    Button("应用到全部 \(layerCount) 个层") {
                        let behavior = KeyBehavior(
                            tap: .voiceToggle(viewModel.wizardToggleChord, tapCount: viewModel.wizardToggleTapCount),
                            doubleTap: viewModel.wizardDoubleTapCyclesMic ? .cycleVoiceMicSource : nil,
                            hold: .continuous(.voicePushToTalk(viewModel.wizardPTTChord)),
                            timing: TimingOverride(holdMs: 220, doubleTapWindowMs: 200),
                            hudLabel: "语音"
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
            title: "语音会话时序与回退策略",
            badge: "随配置保存",
            subtitle: "控制遥控器麦首尾音频缓冲、提交保护窗及麦源不可用时的自动兜底。",
            palette: palette,
            headerAccessory: {
                Button("恢复默认") {
                    viewModel.mutate { $0.voiceTiming = .default }
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .disabled(vt == .default)
            }
        ) {
            VStack(alignment: .leading, spacing: KM.Space.md) {
                KMCheckboxRow(
                    title: "指定物理麦或遥控器麦不可用时，自动回退至系统默认麦克风",
                    isOn: Binding<Bool>(
                        get: { vt.fallbackToSystemWhenUnavailable },
                        set: { enabled in viewModel.mutate { $0.voiceTiming.fallbackToSystemWhenUnavailable = enabled } }
                    ),
                    palette: palette,
                    font: KM.TypeScale.label(.regular)
                )

                HStack(spacing: KM.Space.lg) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("提交恢复窗")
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
                        Text("尾音排空上限")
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
                        Text("Pre-Roll 上限")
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

    private func remoteMicTitle(_ voice: VoiceSessionSnapshot) -> String {
        if let vmic = voice.activeVirtualMic {
            return vmic.isKeymoteVirtualMic ? "遥控器麦（KeymoteMic）" : "遥控器麦（经 \(vmic.name)）"
        }
        return "遥控器麦（需安装虚拟麦驱动）"
    }
}
