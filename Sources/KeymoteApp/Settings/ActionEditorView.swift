import AppKit
import KeymoteCore
import KeymoteMac
import SwiftUI

/// Unified CrAnE-styled editor for any global `Action` across all 4 categories:
/// `.input` (KeyChord / Mouse / Scroll / Media), `.os` (Native macOS / Voice / App / CLI),
/// `.engine` (Layer / Overview / Tool / Reset), and `.macro` (non-recursive ordered steps).
struct ActionEditorView: View {
    @Binding var action: Action
    let availableLayers: [Layer]
    let availableAudioInputs: [AudioInputDeviceInfo]
    let palette: KM.PopoverPalette
    var allowEngineAndMacro: Bool = true
    var allowExternalCommands: Bool = true
    var toolNameProvider: ((ToolID) -> String)? = nil
    var onEnableExternalCommands: (() -> Void)? = nil
    var onRecordingStateChanged: ((Bool) -> Void)? = nil

    private var allowedCategories: [ActionCategory] {
        allowEngineAndMacro ? ActionCategory.allCases : [.input, .os]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KM.Space.sm) {
            KMSegmentedControl(
                options: allowedCategories,
                selection: Binding<ActionCategory>(
                    get: { action.category },
                    set: { switchCategory(to: $0) }
                ),
                palette: palette,
                title: \.displayName
            )

            switch action {
            case .input(let inputAction):
                inputActionEditor(inputAction)
            case .os(let osAction):
                osActionEditor(osAction)
            case .engine(let engineAction):
                engineActionEditor(engineAction)
            case .macro(let macroAction):
                macroActionEditor(macroAction)
            }
        }
    }

    private func switchCategory(to category: ActionCategory) {
        guard action.category != category else { return }
        switch category {
        case .input:
            action = .input(.keyChord(KeyChord(key: .space)))
        case .os:
            action = .os(.missionControl)
        case .engine:
            action = .engine(.cycleLayer(step: 1))
        case .macro:
            action = .macro(MacroAction(steps: [.keyChord(KeyChord(key: .space))], defaultDelayMs: 16, label: L10n.tr("actionEditor.defaultMacroLabel")))
        }
    }

    // MARK: - 1. Input Actions

    private enum InputKind: CaseIterable {
        case keyChord
        case mouseClick
        case mediaKey
        case scrollStep

        var displayName: String {
            switch self {
            case .keyChord: return L10n.tr("actionEditor.inputKind.keyChord")
            case .mouseClick: return L10n.tr("actionEditor.inputKind.mouseClick")
            case .mediaKey: return L10n.tr("actionEditor.inputKind.mediaKey")
            case .scrollStep: return L10n.tr("actionEditor.inputKind.scrollStep")
            }
        }
    }

    private func inputKind(of act: InputAction) -> InputKind {
        switch act {
        case .keyChord: return .keyChord
        case .mouseClick: return .mouseClick
        case .mediaKey: return .mediaKey
        case .scrollStep: return .scrollStep
        }
    }

    @ViewBuilder
    private func inputActionEditor(_ current: InputAction) -> some View {
        VStack(alignment: .leading, spacing: KM.Space.xs) {
            KMFormRow(label: L10n.tr("actionEditor.label.inputType"), palette: palette) {
                KMMenuPicker(
                    options: InputKind.allCases,
                    selection: Binding<InputKind>(
                        get: { inputKind(of: current) },
                        set: { next in
                            switch next {
                            case .keyChord: action = .input(.keyChord(KeyChord(key: .space)))
                            case .mouseClick: action = .input(.mouseClick(.left))
                            case .mediaKey: action = .input(.mediaKey(.playPause))
                            case .scrollStep: action = .input(.scrollStep(.down, pixels: 120))
                            }
                        }
                    ),
                    palette: palette,
                    title: \.displayName
                )
            }

            switch current {
            case .keyChord(let chord):
                KMFormRow(label: L10n.tr("actionEditor.label.chord"), palette: palette) {
                    KeyChordRecorderView(
                        chord: Binding(
                            get: { chord },
                            set: { action = .input(.keyChord($0)) }
                        ),
                        palette: palette,
                        allowModifierOnly: true,
                        onRecordingStateChanged: onRecordingStateChanged
                    )
                }

            case .mouseClick(let btn):
                KMFormRow(label: L10n.tr("actionEditor.label.mouseButton"), palette: palette) {
                    KMSegmentedControl(
                        options: [MouseButton.left, .right, .middle],
                        selection: Binding<MouseButton>(
                            get: { btn },
                            set: { action = .input(.mouseClick($0)) }
                        ),
                        palette: palette,
                        title: \.displayLabel
                    )
                }

            case .mediaKey(let media):
                KMFormRow(label: L10n.tr("actionEditor.label.mediaKey"), palette: palette) {
                    KMMenuPicker(
                        options: [MediaKey.playPause, .nextTrack, .previousTrack, .volumeUp, .volumeDown, .mute, .brightnessUp, .brightnessDown],
                        selection: Binding<MediaKey>(
                            get: { media },
                            set: { action = .input(.mediaKey($0)) }
                        ),
                        palette: palette,
                        title: \.displayLabel
                    )
                }

            case .scrollStep(let dir, let pixels):
                KMFormRow(label: L10n.tr("actionEditor.label.scrollDirStep"), palette: palette) {
                    HStack(spacing: KM.Space.xs) {
                        KMMenuPicker(
                            options: [ScrollDirection.up, .down, .left, .right],
                            selection: Binding<ScrollDirection>(
                                get: { dir },
                                set: { action = .input(.scrollStep($0, pixels: pixels)) }
                            ),
                            palette: palette,
                            title: \.displayLabel
                        )
                        .frame(width: 112)

                        KMStepperPill(
                            value: Binding<Int>(
                                get: { pixels },
                                set: { action = .input(.scrollStep(dir, pixels: $0)) }
                            ),
                            range: 10...1200,
                            step: 20,
                            unit: "px",
                            palette: palette
                        )
                    }
                }
            }
        }
    }

    // MARK: - 2. OS Actions

    private enum OSKind: CaseIterable {
        case missionControl
        case showDesktop
        case appExpose
        case launchpad
        case screenshotToolbar
        case switchInputSource
        case voiceToggle
        case cycleVoiceMicSource
        case setVoiceMicSource
        case activateApp
        case runCommand

        var displayName: String {
            switch self {
            case .missionControl: return L10n.tr("actionEditor.osKind.missionControl")
            case .showDesktop: return L10n.tr("actionEditor.osKind.showDesktop")
            case .appExpose: return L10n.tr("actionEditor.osKind.appExpose")
            case .launchpad: return L10n.tr("actionEditor.osKind.launchpad")
            case .screenshotToolbar: return L10n.tr("actionEditor.osKind.screenshotToolbar")
            case .switchInputSource: return L10n.tr("actionEditor.osKind.switchInputSource")
            case .voiceToggle: return L10n.tr("actionEditor.osKind.voiceToggle")
            case .cycleVoiceMicSource: return L10n.tr("actionEditor.osKind.cycleVoiceMicSource")
            case .setVoiceMicSource: return L10n.tr("actionEditor.osKind.setVoiceMicSource")
            case .activateApp: return L10n.tr("actionEditor.osKind.activateApp")
            case .runCommand: return L10n.tr("actionEditor.osKind.runCommand")
            }
        }
    }

    private func osKind(of act: OSAction) -> OSKind {
        switch act {
        case .missionControl: return .missionControl
        case .showDesktop: return .showDesktop
        case .appExpose: return .appExpose
        case .launchpad: return .launchpad
        case .screenshotToolbar: return .screenshotToolbar
        case .switchInputSource: return .switchInputSource
        case .voiceToggle: return .voiceToggle
        case .cycleVoiceMicSource: return .cycleVoiceMicSource
        case .setVoiceMicSource: return .setVoiceMicSource
        case .activateApp: return .activateApp
        case .runCommand: return .runCommand
        }
    }

    @ViewBuilder
    private func osActionEditor(_ current: OSAction) -> some View {
        VStack(alignment: .leading, spacing: KM.Space.xs) {
            KMFormRow(label: L10n.tr("actionEditor.label.osAction"), palette: palette) {
                KMMenuPicker(
                    options: OSKind.allCases,
                    selection: Binding<OSKind>(
                        get: { osKind(of: current) },
                        set: { next in
                            switch next {
                            case .missionControl: action = .os(.missionControl)
                            case .showDesktop: action = .os(.showDesktop)
                            case .appExpose: action = .os(.appExpose)
                            case .launchpad: action = .os(.launchpad)
                            case .screenshotToolbar: action = .os(.screenshotToolbar)
                            case .switchInputSource: action = .os(.switchInputSource)
                            case .voiceToggle: action = .os(.voiceToggle(DefaultKeymap.defaultVoiceToggleChord, tapCount: 2))
                            case .cycleVoiceMicSource: action = .os(.cycleVoiceMicSource)
                            case .setVoiceMicSource: action = .os(.setVoiceMicSource(.systemDefault))
                            case .activateApp: action = .os(.activateApp(bundleID: "com.apple.Safari"))
                            case .runCommand: action = .os(.runCommand(CommandSpec(executable: "/usr/local/bin/", arguments: [], label: nil)))
                            }
                        }
                    ),
                    palette: palette,
                    title: \.displayName
                )
            }

            switch current {
            case .voiceToggle(let chord, let tapCount):
                KMFormRow(label: L10n.tr("actionEditor.label.wakeChord"), palette: palette) {
                    KeyChordRecorderView(
                        chord: Binding(
                            get: { chord },
                            set: { action = .os(.voiceToggle($0, tapCount: tapCount)) }
                        ),
                        palette: palette,
                        allowModifierOnly: true,
                        onRecordingStateChanged: onRecordingStateChanged
                    )
                }

                KMFormRow(label: L10n.tr("actionEditor.label.tapCount"), palette: palette) {
                    KMSegmentedControl(
                        options: [1, 2, 3],
                        selection: Binding<Int>(
                            get: { tapCount },
                            set: { action = .os(.voiceToggle(chord, tapCount: $0)) }
                        ),
                        palette: palette
                    ) { count in
                        switch count {
                        case 1: return L10n.tr("actionEditor.tapCount.1")
                        case 2: return L10n.tr("actionEditor.tapCount.2")
                        default: return L10n.tr("actionEditor.tapCount.3")
                        }
                    }
                }

            case .setVoiceMicSource(let src):
                let sourceOptions: [String] = ["system", "remote"] + availableAudioInputs.map { "device:\($0.uid)" }
                KMFormRow(label: L10n.tr("actionEditor.label.targetMic"), palette: palette) {
                    KMMenuPicker(
                        options: sourceOptions,
                        selection: Binding<String>(
                            get: { src.stableID },
                            set: { id in
                                if id == "system" {
                                    action = .os(.setVoiceMicSource(.systemDefault))
                                } else if id == "remote" {
                                    action = .os(.setVoiceMicSource(.remoteMic))
                                } else if id.hasPrefix("device:") {
                                    let uid = String(id.dropFirst("device:".count))
                                    let name = availableAudioInputs.first(where: { $0.uid == uid })?.name ?? uid
                                    action = .os(.setVoiceMicSource(.audioDevice(uid: uid, name: name)))
                                }
                            }
                        ),
                        palette: palette
                    ) { id in
                        if id == "system" { return L10n.tr("actionEditor.micOption.system") }
                        if id == "remote" { return L10n.tr("actionEditor.micOption.remote") }
                        let uid = String(id.dropFirst("device:".count))
                        if let dev = availableAudioInputs.first(where: { $0.uid == uid }) {
                            return "\(dev.name) · \(dev.transport.shortLabel)"
                        }
                        return uid
                    }
                }

            case .activateApp(let bundleID):
                KMFormRow(label: L10n.tr("actionEditor.label.appID"), palette: palette) {
                    HStack(spacing: KM.Space.xs) {
                        KMTextField(
                            placeholder: "com.apple.Safari",
                            text: Binding<String>(
                                get: { bundleID },
                                set: { action = .os(.activateApp(bundleID: $0)) }
                            ),
                            palette: palette,
                            mono: true
                        )

                        Button(L10n.tr("actionEditor.pickApp")) {
                            if let picked = pickApplicationBundleID() {
                                action = .os(.activateApp(bundleID: picked))
                            }
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                        .fixedSize()
                    }
                }

            case .runCommand(let spec):
                commandSpecEditor(spec)

            default:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private func commandSpecEditor(_ spec: CommandSpec) -> some View {
        let executableExists = !spec.executable.isEmpty && FileManager.default.isExecutableFile(atPath: spec.executable)

        VStack(alignment: .leading, spacing: KM.Space.xs) {
            KMFormRow(label: L10n.tr("actionEditor.label.executable"), palette: palette) {
                HStack(spacing: KM.Space.xs) {
                    KMTextField(
                        placeholder: "/usr/local/bin/tool",
                        text: Binding<String>(
                            get: { spec.executable },
                            set: {
                                var next = spec
                                next.executable = $0
                                action = .os(.runCommand(next))
                            }
                        ),
                        palette: palette,
                        mono: true
                    )

                    Button(L10n.tr("actionEditor.browse")) {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = true
                        panel.canChooseDirectories = false
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let url = panel.url {
                            var next = spec
                            next.executable = url.path
                            action = .os(.runCommand(next))
                        }
                    }
                    .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    .fixedSize()
                }
            }

            HStack(spacing: KM.Space.xs) {
                Spacer().frame(width: 72)
                Circle()
                    .fill(executableExists ? palette.inkPrimary : palette.warning)
                    .frame(width: 5, height: 5)
                Text(executableExists ? L10n.tr("actionEditor.execValid") : L10n.tr("actionEditor.execInvalid"))
                    .font(KM.TypeScale.micro(.regular, mono: true))
                    .foregroundStyle(executableExists ? palette.inkMuted : palette.warning)
            }

            KMFormRow(label: L10n.tr("actionEditor.label.arguments"), palette: palette) {
                KMTextField(
                    placeholder: L10n.tr("actionEditor.argumentsPlaceholder"),
                    text: Binding<String>(
                        get: { spec.arguments.joined(separator: " ") },
                        set: { raw in
                            var next = spec
                            next.arguments = raw.split(whereSeparator: \.isWhitespace).map(String.init)
                            action = .os(.runCommand(next))
                        }
                    ),
                    palette: palette,
                    mono: true
                )
            }

            KMFormRow(label: L10n.tr("actionEditor.label.shortTitle"), palette: palette) {
                KMTextField(
                    placeholder: L10n.tr("actionEditor.shortTitlePlaceholder"),
                    text: Binding<String>(
                        get: { spec.label ?? "" },
                        set: { raw in
                            var next = spec
                            next.label = raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : raw
                            action = .os(.runCommand(next))
                        }
                    ),
                    palette: palette
                )
            }

            if !allowExternalCommands {
                HStack(spacing: KM.Space.xs) {
                    Circle()
                        .fill(palette.warning)
                        .frame(width: 5, height: 5)
                    Text(L10n.tr("actionEditor.commandsBlocked"))
                        .font(KM.TypeScale.micro(.regular))
                        .foregroundStyle(palette.warning)
                    Spacer()
                    if let onEnableExternalCommands {
                        Button(L10n.tr("actionEditor.allowNow")) {
                            onEnableExternalCommands()
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, warningHighlight: true, compact: true))
                        .fixedSize()
                    }
                }
                .padding(.horizontal, KM.Space.sm)
                .padding(.vertical, KM.Space.xs)
                .background(
                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                        .fill(palette.canvas)
                        .overlay(
                            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                .strokeBorder(palette.warning.opacity(0.45), lineWidth: KM.Stroke.hairline)
                        )
                )
            }
        }
    }

    // MARK: - 3. Engine Actions

    private enum EngineKind: CaseIterable {
        case cycleLayerNext
        case cycleLayerPrev
        case setLayer
        case toggleLayer
        case resetLayer
        case pushTransient
        case popTransient
        case toggleOverview
        case openTool
        case resetAll

        var displayName: String {
            switch self {
            case .cycleLayerNext: return L10n.tr("actionEditor.engineKind.cycleNext")
            case .cycleLayerPrev: return L10n.tr("actionEditor.engineKind.cyclePrev")
            case .setLayer: return L10n.tr("actionEditor.engineKind.setLayer")
            case .toggleLayer: return L10n.tr("actionEditor.engineKind.toggleLayer")
            case .resetLayer: return L10n.tr("actionEditor.engineKind.resetLayer")
            case .pushTransient: return L10n.tr("actionEditor.engineKind.pushTransient")
            case .popTransient: return L10n.tr("actionEditor.engineKind.popTransient")
            case .toggleOverview: return L10n.tr("actionEditor.engineKind.toggleOverview")
            case .openTool: return L10n.tr("actionEditor.engineKind.openTool")
            case .resetAll: return L10n.tr("actionEditor.engineKind.resetAll")
            }
        }
    }

    private func engineKind(of act: EngineAction) -> EngineKind {
        switch act {
        case .cycleLayer(let step): return step >= 0 ? .cycleLayerNext : .cycleLayerPrev
        case .setLayer: return .setLayer
        case .toggleLayer: return .toggleLayer
        case .resetLayer: return .resetLayer
        case .pushTransient: return .pushTransient
        case .popTransient: return .popTransient
        case .toggleOverview: return .toggleOverview
        case .openTool: return .openTool
        case .resetAll: return .resetAll
        }
    }

    @ViewBuilder
    private func engineActionEditor(_ current: EngineAction) -> some View {
        let fallbackLayerID = availableLayers.first?.id ?? .window

        VStack(alignment: .leading, spacing: KM.Space.xs) {
            KMFormRow(label: L10n.tr("actionEditor.label.engineAction"), palette: palette) {
                KMMenuPicker(
                    options: EngineKind.allCases,
                    selection: Binding<EngineKind>(
                        get: { engineKind(of: current) },
                        set: { next in
                            switch next {
                            case .cycleLayerNext: action = .engine(.cycleLayer(step: 1))
                            case .cycleLayerPrev: action = .engine(.cycleLayer(step: -1))
                            case .setLayer: action = .engine(.setLayer(fallbackLayerID))
                            case .toggleLayer: action = .engine(.toggleLayer(fallbackLayerID))
                            case .resetLayer: action = .engine(.resetLayer)
                            case .pushTransient: action = .engine(.pushTransient(fallbackLayerID, timeoutMs: nil))
                            case .popTransient: action = .engine(.popTransient)
                            case .toggleOverview: action = .engine(.toggleOverview)
                            case .openTool: action = .engine(.openTool(.gridPointer))
                            case .resetAll: action = .engine(.resetAll)
                            }
                        }
                    ),
                    palette: palette,
                    title: \.displayName
                )
            }

            switch current {
            case .setLayer(let id):
                layerPickerRow(selected: id) { action = .engine(.setLayer($0)) }

            case .toggleLayer(let id):
                layerPickerRow(selected: id) { action = .engine(.toggleLayer($0)) }

            case .pushTransient(let id, let timeoutMs):
                layerPickerRow(selected: id) { action = .engine(.pushTransient($0, timeoutMs: timeoutMs)) }
                KMFormRow(label: L10n.tr("actionEditor.label.prefixTimeout"), palette: palette) {
                    HStack(spacing: KM.Space.sm) {
                        KMCheckboxRow(
                            title: L10n.tr("actionEditor.custom"),
                            isOn: Binding<Bool>(
                                get: { timeoutMs != nil },
                                set: { action = .engine(.pushTransient(id, timeoutMs: $0 ? 1500 : nil)) }
                            ),
                            palette: palette
                        )
                        if let t = timeoutMs {
                            KMStepperPill(
                                value: Binding<Int>(
                                    get: { t },
                                    set: { action = .engine(.pushTransient(id, timeoutMs: $0)) }
                                ),
                                range: 200...15000,
                                step: 100,
                                unit: "ms",
                                palette: palette
                            )
                        }
                    }
                }

            case .openTool(let toolID):
                KMFormRow(label: L10n.tr("actionEditor.label.targetTool"), palette: palette) {
                    KMMenuPicker(
                        options: [ToolID.gridPointer, .virtualKeyboard, .toolPalette, .appSwitcher],
                        selection: Binding<ToolID>(
                            get: { toolID },
                            set: { action = .engine(.openTool($0)) }
                        ),
                        palette: palette
                    ) { tool in
                        if let custom = toolNameProvider?(tool) {
                            return custom
                        }
                        switch tool {
                        case .gridPointer: return ToolID.gridPointer.displayName
                        case .virtualKeyboard: return ToolID.virtualKeyboard.displayName
                        case .toolPalette: return ToolID.toolPalette.displayName
                        case .appSwitcher: return L10n.tr("actionEditor.tool.appSwitcher")
                        default: return tool.displayName
                        }
                    }
                }

            default:
                EmptyView()
            }
        }
    }

    private func layerPickerRow(selected: LayerID, onChange: @escaping (LayerID) -> Void) -> some View {
        let ids = availableLayers.map(\.id)
        return KMFormRow(label: L10n.tr("actionEditor.label.targetLayer"), palette: palette) {
            KMMenuPicker(
                options: ids.isEmpty ? [selected] : ids,
                selection: Binding<LayerID>(
                    get: { selected },
                    set: { onChange($0) }
                ),
                palette: palette
            ) { id in
                if let layer = availableLayers.first(where: { $0.id == id }) {
                    return "\(layer.displayName) (\(layer.id.rawValue))"
                }
                return id.rawValue
            }
        }
    }

    // MARK: - 4. Macro Actions

    @ViewBuilder
    private func macroActionEditor(_ current: MacroAction) -> some View {
        VStack(alignment: .leading, spacing: KM.Space.xs) {
            KMFormRow(label: L10n.tr("actionEditor.label.macroTitle"), palette: palette) {
                HStack(spacing: KM.Space.xs) {
                    KMTextField(
                        placeholder: L10n.tr("actionEditor.optional"),
                        text: Binding<String>(
                            get: { current.label ?? "" },
                            set: { raw in
                                var next = current
                                next.label = raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : raw
                                action = .macro(next)
                            }
                        ),
                        palette: palette
                    )

                    KMStepperPill(
                        value: Binding<Int>(
                            get: { current.defaultDelayMs },
                            set: { val in
                                var next = current
                                next.defaultDelayMs = val
                                action = .macro(next)
                            }
                        ),
                        range: 0...500,
                        step: 4,
                        unit: "ms",
                        palette: palette
                    )
                }
            }

            VStack(spacing: KM.Space.xs) {
                ForEach(Array(current.steps.enumerated()), id: \.offset) { idx, step in
                    macroStepRow(index: idx, step: step, macro: current)
                }
            }

            HStack(spacing: KM.Space.xs) {
                Button(L10n.tr("actionEditor.macro.addKey")) {
                    var next = current
                    next.steps.append(.keyChord(KeyChord(key: .space)))
                    action = .macro(next)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                Button(L10n.tr("actionEditor.macro.addOS")) {
                    var next = current
                    next.steps.append(.os(.missionControl))
                    action = .macro(next)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                Button(L10n.tr("actionEditor.macro.addDelay")) {
                    var next = current
                    next.steps.append(.delay(ms: 60))
                    action = .macro(next)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
            }
        }
    }

    @ViewBuilder
    private func macroStepRow(index: Int, step: MacroStep, macro: MacroAction) -> some View {
        VStack(alignment: .leading, spacing: KM.Space.xs) {
            HStack(spacing: KM.Space.xs) {
                Text(L10n.tr("actionEditor.macro.step", index + 1))
                    .font(KM.TypeScale.micro(.semibold, mono: true))
                    .foregroundStyle(palette.inkMuted)

                Spacer()

                if index > 0 {
                    Button {
                        var next = macro
                        next.steps.swapAt(index, index - 1)
                        action = .macro(next)
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.inkSecondary)
                }

                if index + 1 < macro.steps.count {
                    Button {
                        var next = macro
                        next.steps.swapAt(index, index + 1)
                        action = .macro(next)
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.inkSecondary)
                }

                Button {
                    var next = macro
                    next.steps.remove(at: index)
                    action = .macro(next)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(palette.inkMuted)
                .disabled(macro.steps.count <= 1)
            }

            switch step {
            case .delay(let ms):
                KMFormRow(label: L10n.tr("actionEditor.macro.delay"), palette: palette) {
                    KMStepperPill(
                        value: Binding<Int>(
                            get: { ms },
                            set: { newMs in
                                var next = macro
                                next.steps[index] = .delay(ms: newMs)
                                action = .macro(next)
                            }
                        ),
                        range: 0...5000,
                        step: 20,
                        unit: "ms",
                        palette: palette
                    )
                }

            case .input(let inp):
                ActionEditorView(
                    action: Binding<Action>(
                        get: { .input(inp) },
                        set: { updated in
                            var next = macro
                            switch updated {
                            case .input(let i): next.steps[index] = .input(i)
                            case .os(let o): next.steps[index] = .os(o)
                            default: break
                            }
                            action = .macro(next)
                        }
                    ),
                    availableLayers: availableLayers,
                    availableAudioInputs: availableAudioInputs,
                    palette: palette,
                    allowEngineAndMacro: false,
                    allowExternalCommands: allowExternalCommands,
                    onEnableExternalCommands: onEnableExternalCommands,
                    onRecordingStateChanged: onRecordingStateChanged
                )

            case .os(let os):
                ActionEditorView(
                    action: Binding<Action>(
                        get: { .os(os) },
                        set: { updated in
                            var next = macro
                            switch updated {
                            case .input(let i): next.steps[index] = .input(i)
                            case .os(let o): next.steps[index] = .os(o)
                            default: break
                            }
                            action = .macro(next)
                        }
                    ),
                    availableLayers: availableLayers,
                    availableAudioInputs: availableAudioInputs,
                    palette: palette,
                    allowEngineAndMacro: false,
                    allowExternalCommands: allowExternalCommands,
                    onEnableExternalCommands: onEnableExternalCommands,
                    onRecordingStateChanged: onRecordingStateChanged
                )
            }
        }
        .padding(KM.Space.sm)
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

/// Shared helper to pick a `.app` bundle via `NSOpenPanel` and return its `CFBundleIdentifier`.
@MainActor
func pickApplicationBundleID() -> String? {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.applicationBundle]
    panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
    panel.canChooseFiles = true
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url else { return nil }
    return Bundle(url: url)?.bundleIdentifier
}

/// Editor for a single key's `HoldAction` (`trigger` / `repeat` / `continuous`).
struct HoldActionEditorView: View {
    @Binding var hold: HoldAction
    let defaultMotion: MotionConfig
    let availableLayers: [Layer]
    let availableAudioInputs: [AudioInputDeviceInfo]
    let palette: KM.PopoverPalette
    var allowExternalCommands: Bool = true
    var toolNameProvider: ((ToolID) -> String)? = nil
    var onEnableExternalCommands: (() -> Void)? = nil
    var onRecordingStateChanged: ((Bool) -> Void)? = nil

    private enum HoldMode: CaseIterable {
        case trigger
        case `repeat`
        case continuous

        var displayName: String {
            switch self {
            case .trigger: return L10n.tr("actionEditor.holdMode.trigger")
            case .repeat: return L10n.tr("actionEditor.holdMode.repeat")
            case .continuous: return L10n.tr("actionEditor.holdMode.continuous")
            }
        }
    }

    private var currentMode: HoldMode {
        switch hold {
        case .trigger: return .trigger
        case .repeat: return .repeat
        case .continuous: return .continuous
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KM.Space.sm) {
            KMSegmentedControl(
                options: HoldMode.allCases,
                selection: Binding<HoldMode>(
                    get: { currentMode },
                    set: { switchMode(to: $0) }
                ),
                palette: palette,
                title: \.displayName
            )

            switch hold {
            case .trigger(let act):
                ActionEditorView(
                    action: Binding(get: { act }, set: { hold = .trigger($0) }),
                    availableLayers: availableLayers,
                    availableAudioInputs: availableAudioInputs,
                    palette: palette,
                    allowExternalCommands: allowExternalCommands,
                    toolNameProvider: toolNameProvider,
                    onEnableExternalCommands: onEnableExternalCommands,
                    onRecordingStateChanged: onRecordingStateChanged
                )

            case .repeat(let act, let fireOnDown, let delayMs, let intervalMs):
                ActionEditorView(
                    action: Binding(get: { act }, set: { hold = .repeat($0, fireOnDown: fireOnDown, delayMs: delayMs, intervalMs: intervalMs) }),
                    availableLayers: availableLayers,
                    availableAudioInputs: availableAudioInputs,
                    palette: palette,
                    allowExternalCommands: allowExternalCommands,
                    toolNameProvider: toolNameProvider,
                    onEnableExternalCommands: onEnableExternalCommands,
                    onRecordingStateChanged: onRecordingStateChanged
                )

                KMCheckboxRow(
                    title: L10n.tr("actionEditor.repeat.fireOnDown"),
                    isOn: Binding<Bool>(
                        get: { fireOnDown },
                        set: { hold = .repeat(act, fireOnDown: $0, delayMs: delayMs, intervalMs: intervalMs) }
                    ),
                    palette: palette
                )

                KMCheckboxRow(
                    title: L10n.tr("actionEditor.repeat.customTiming"),
                    isOn: Binding<Bool>(
                        get: { delayMs != nil || intervalMs != nil },
                        set: { enabled in
                            hold = .repeat(
                                act,
                                fireOnDown: fireOnDown,
                                delayMs: enabled ? (delayMs ?? 240) : nil,
                                intervalMs: enabled ? (intervalMs ?? 80) : nil
                            )
                        }
                    ),
                    palette: palette
                )

                if delayMs != nil || intervalMs != nil {
                    HStack(spacing: KM.Space.md) {
                        HStack(spacing: KM.Space.xs) {
                            Text(L10n.tr("actionEditor.repeat.delay"))
                                .font(KM.TypeScale.caption(.medium))
                                .foregroundStyle(palette.inkSecondary)
                                .fixedSize(horizontal: true, vertical: false)
                            KMStepperPill(
                                value: Binding<Int>(
                                    get: { delayMs ?? 240 },
                                    set: { hold = .repeat(act, fireOnDown: fireOnDown, delayMs: $0, intervalMs: intervalMs) }
                                ),
                                range: 50...1500,
                                step: 10,
                                unit: "ms",
                                palette: palette
                            )
                        }

                        HStack(spacing: KM.Space.xs) {
                            Text(L10n.tr("actionEditor.repeat.interval"))
                                .font(KM.TypeScale.caption(.medium))
                                .foregroundStyle(palette.inkSecondary)
                                .fixedSize(horizontal: true, vertical: false)
                            KMStepperPill(
                                value: Binding<Int>(
                                    get: { intervalMs ?? 80 },
                                    set: { hold = .repeat(act, fireOnDown: fireOnDown, delayMs: delayMs, intervalMs: $0) }
                                ),
                                range: 20...1000,
                                step: 5,
                                unit: "ms",
                                palette: palette
                            )
                        }
                    }
                }

            case .continuous(let cont):
                continuousActionEditor(cont)
            }
        }
    }

    private enum ContinuousKind: CaseIterable {
        case movePointer
        case smoothScroll
        case voicePushToTalk
        case holdChord
        case peekOverview

        var displayName: String {
            switch self {
            case .movePointer: return L10n.tr("actionEditor.contKind.movePointer")
            case .smoothScroll: return L10n.tr("actionEditor.contKind.smoothScroll")
            case .voicePushToTalk: return L10n.tr("actionEditor.contKind.voicePTT")
            case .holdChord: return L10n.tr("actionEditor.contKind.holdChord")
            case .peekOverview: return L10n.tr("actionEditor.contKind.peekOverview")
            }
        }
    }

    private func continuousKind(of c: ContinuousAction) -> ContinuousKind {
        switch c {
        case .movePointer: return .movePointer
        case .smoothScroll: return .smoothScroll
        case .voicePushToTalk: return .voicePushToTalk
        case .holdChord: return .holdChord
        case .peekOverview: return .peekOverview
        }
    }

    @ViewBuilder
    private func continuousActionEditor(_ current: ContinuousAction) -> some View {
        VStack(alignment: .leading, spacing: KM.Space.xs) {
            KMFormRow(label: L10n.tr("actionEditor.label.contType"), palette: palette) {
                KMMenuPicker(
                    options: ContinuousKind.allCases,
                    selection: Binding<ContinuousKind>(
                        get: { continuousKind(of: current) },
                        set: { next in
                            switch next {
                            case .movePointer: hold = .continuous(.movePointer(.up, profile: defaultMotion.pointer))
                            case .smoothScroll: hold = .continuous(.smoothScroll(.down, profile: defaultMotion.scroll))
                            case .voicePushToTalk: hold = .continuous(.voicePushToTalk(DefaultKeymap.defaultVoicePushToTalkChord))
                            case .holdChord: hold = .continuous(.holdChord(KeyChord(modifiers: [.leftCommand], key: nil)))
                            case .peekOverview: hold = .continuous(.peekOverview)
                            }
                        }
                    ),
                    palette: palette,
                    title: \.displayName
                )
            }

            switch current {
            case .movePointer(let dir, let profile):
                KMFormRow(label: L10n.tr("actionEditor.label.moveDir"), palette: palette) {
                    KMSegmentedControl(
                        options: [Direction2D.up, .down, .left, .right],
                        selection: Binding<Direction2D>(
                            get: { dir },
                            set: { hold = .continuous(.movePointer($0, profile: profile)) }
                        ),
                        palette: palette
                    ) { L10n.tr("actionEditor.pointerDir", $0.symbol) }
                }

                if profile != defaultMotion.pointer {
                    HStack {
                        Text(L10n.tr("actionEditor.customPointerCurve", Int(profile.maxSpeedPtPerSec)))
                            .font(KM.TypeScale.micro(.regular, mono: true))
                            .foregroundStyle(palette.inkMuted)
                        Spacer()
                        Button(L10n.tr("actionEditor.followGlobal")) {
                            hold = .continuous(.movePointer(dir, profile: defaultMotion.pointer))
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    }
                }

            case .smoothScroll(let dir, let profile):
                KMFormRow(label: L10n.tr("actionEditor.label.scrollDir"), palette: palette) {
                    KMSegmentedControl(
                        options: [ScrollDirection.up, .down, .left, .right],
                        selection: Binding<ScrollDirection>(
                            get: { dir },
                            set: { hold = .continuous(.smoothScroll($0, profile: profile)) }
                        ),
                        palette: palette,
                        title: \.displayLabel
                    )
                }

                if profile != defaultMotion.scroll {
                    HStack {
                        Text(L10n.tr("actionEditor.customScrollCurve", Int(profile.maxSpeedPxPerSec)))
                            .font(KM.TypeScale.micro(.regular, mono: true))
                            .foregroundStyle(palette.inkMuted)
                        Spacer()
                        Button(L10n.tr("actionEditor.followGlobal")) {
                            hold = .continuous(.smoothScroll(dir, profile: defaultMotion.scroll))
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    }
                }

            case .voicePushToTalk(let chord):
                KMFormRow(label: L10n.tr("actionEditor.label.pttChord"), palette: palette) {
                    KeyChordRecorderView(
                        chord: Binding(
                            get: { chord },
                            set: { hold = .continuous(.voicePushToTalk($0)) }
                        ),
                        palette: palette,
                        allowModifierOnly: true,
                        onRecordingStateChanged: onRecordingStateChanged
                    )
                }

            case .holdChord(let chord):
                KMFormRow(label: L10n.tr("actionEditor.label.holdChord"), palette: palette) {
                    KeyChordRecorderView(
                        chord: Binding(
                            get: { chord },
                            set: { hold = .continuous(.holdChord($0)) }
                        ),
                        palette: palette,
                        allowModifierOnly: true,
                        onRecordingStateChanged: onRecordingStateChanged
                    )
                }

            case .peekOverview:
                EmptyView()
            }
        }
    }

    private func switchMode(to mode: HoldMode) {
        guard currentMode != mode else { return }
        switch mode {
        case .trigger:
            hold = .trigger(.openTool(.gridPointer))
        case .repeat:
            hold = .repeat(.keyChord(KeyChord(key: .rightArrow)), fireOnDown: true, delayMs: nil, intervalMs: nil)
        case .continuous:
            hold = .continuous(.movePointer(.up, profile: defaultMotion.pointer))
        }
    }
}
