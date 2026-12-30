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
            action = .macro(MacroAction(steps: [.keyChord(KeyChord(key: .space))], defaultDelayMs: 16, label: "自定义宏"))
        }
    }

    // MARK: - 1. Input Actions

    private enum InputKind: String, CaseIterable {
        case keyChord = "快捷键"
        case mouseClick = "鼠标点击"
        case mediaKey = "媒体键"
        case scrollStep = "单步滚轮"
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
            KMFormRow(label: "输入类型", palette: palette) {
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
                    title: \.rawValue
                )
            }

            switch current {
            case .keyChord(let chord):
                KMFormRow(label: "按键组合", palette: palette) {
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
                KMFormRow(label: "鼠标按键", palette: palette) {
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
                KMFormRow(label: "媒体键", palette: palette) {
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
                KMFormRow(label: "方向与步距", palette: palette) {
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
                        .frame(width: 96)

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

    private enum OSKind: String, CaseIterable {
        case missionControl = "调度中心"
        case showDesktop = "显示桌面"
        case appExpose = "应用窗口"
        case launchpad = "应用启动台"
        case screenshotToolbar = "截屏工具栏"
        case switchInputSource = "切换输入法"
        case voiceToggle = "语音开关热键"
        case cycleVoiceMicSource = "循环切换语音麦源"
        case setVoiceMicSource = "指定语音麦源"
        case activateApp = "激活应用"
        case runCommand = "执行外部命令"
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
            KMFormRow(label: "系统动作", palette: palette) {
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
                    title: \.rawValue
                )
            }

            switch current {
            case .voiceToggle(let chord, let tapCount):
                KMFormRow(label: "唤醒热键", palette: palette) {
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

                KMFormRow(label: "连按次数", palette: palette) {
                    KMSegmentedControl(
                        options: [1, 2, 3],
                        selection: Binding<Int>(
                            get: { tapCount },
                            set: { action = .os(.voiceToggle(chord, tapCount: $0)) }
                        ),
                        palette: palette
                    ) { count in
                        switch count {
                        case 1: return "单按 (×1)"
                        case 2: return "双击 (×2)"
                        default: return "三击 (×3)"
                        }
                    }
                }

            case .setVoiceMicSource(let src):
                let sourceOptions: [String] = ["system", "remote"] + availableAudioInputs.map { "device:\($0.uid)" }
                KMFormRow(label: "目标麦源", palette: palette) {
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
                        if id == "system" { return "跟随系统默认麦" }
                        if id == "remote" { return "遥控器麦克风（RC003）" }
                        let uid = String(id.dropFirst("device:".count))
                        if let dev = availableAudioInputs.first(where: { $0.uid == uid }) {
                            return "\(dev.name) · \(dev.transport.shortLabel)"
                        }
                        return uid
                    }
                }

            case .activateApp(let bundleID):
                KMFormRow(label: "应用 ID", palette: palette) {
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

                        Button("选应用") {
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
            KMFormRow(label: "程序路径", palette: palette) {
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

                    Button("浏览") {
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
                Spacer().frame(width: 68)
                Circle()
                    .fill(executableExists ? palette.inkPrimary : palette.warning)
                    .frame(width: 5, height: 5)
                Text(executableExists ? "可执行文件路径有效" : "路径不存在或不可执行（需绝对路径）")
                    .font(KM.TypeScale.micro(.regular, mono: true))
                    .foregroundStyle(executableExists ? palette.inkMuted : palette.warning)
            }

            KMFormRow(label: "命令参数", palette: palette) {
                KMTextField(
                    placeholder: "空格分隔，如 focus left",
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

            KMFormRow(label: "短标题", palette: palette) {
                KMTextField(
                    placeholder: "可选，显示于胶囊与总览",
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
                    Text("外部命令当前处于安全拦截状态")
                        .font(KM.TypeScale.micro(.regular))
                        .foregroundStyle(palette.warning)
                    Spacer()
                    if let onEnableExternalCommands {
                        Button("立即允许") {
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

    private enum EngineKind: String, CaseIterable {
        case cycleLayerNext = "切换下一层"
        case cycleLayerPrev = "切换上一层"
        case setLayer = "切到指定层"
        case toggleLayer = "切换/回弹指定层"
        case resetLayer = "回到默认底座层"
        case pushTransient = "临时前缀层 (&osl)"
        case popTransient = "退出当前前缀层"
        case toggleOverview = "开关全屏总览"
        case openTool = "打开内置工具"
        case resetAll = "全局安全复位"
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
            KMFormRow(label: "引擎动作", palette: palette) {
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
                    title: \.rawValue
                )
            }

            switch current {
            case .setLayer(let id):
                layerPickerRow(selected: id) { action = .engine(.setLayer($0)) }

            case .toggleLayer(let id):
                layerPickerRow(selected: id) { action = .engine(.toggleLayer($0)) }

            case .pushTransient(let id, let timeoutMs):
                layerPickerRow(selected: id) { action = .engine(.pushTransient($0, timeoutMs: timeoutMs)) }
                KMFormRow(label: "前缀超时", palette: palette) {
                    HStack(spacing: KM.Space.sm) {
                        KMCheckboxRow(
                            title: "自定义",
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
                KMFormRow(label: "目标工具", palette: palette) {
                    KMMenuPicker(
                        options: [ToolID.gridPointer, .virtualKeyboard, .appSwitcher],
                        selection: Binding<ToolID>(
                            get: { toolID },
                            set: { action = .engine(.openTool($0)) }
                        ),
                        palette: palette
                    ) { tool in
                        switch tool {
                        case .gridPointer: return "网格指针"
                        case .virtualKeyboard: return "虚拟键盘"
                        case .appSwitcher: return "应用切换（⌘Tab）"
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
        return KMFormRow(label: "目标层", palette: palette) {
            KMMenuPicker(
                options: ids.isEmpty ? [selected] : ids,
                selection: Binding<LayerID>(
                    get: { selected },
                    set: { onChange($0) }
                ),
                palette: palette
            ) { id in
                if let layer = availableLayers.first(where: { $0.id == id }) {
                    return "\(layer.name) (\(layer.id.rawValue))"
                }
                return id.rawValue
            }
        }
    }

    // MARK: - 4. Macro Actions

    @ViewBuilder
    private func macroActionEditor(_ current: MacroAction) -> some View {
        VStack(alignment: .leading, spacing: KM.Space.xs) {
            KMFormRow(label: "宏短标题", palette: palette) {
                HStack(spacing: KM.Space.xs) {
                    KMTextField(
                        placeholder: "可选",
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
                Button("+ 快捷键") {
                    var next = current
                    next.steps.append(.keyChord(KeyChord(key: .space)))
                    action = .macro(next)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                Button("+ 系统动作") {
                    var next = current
                    next.steps.append(.os(.missionControl))
                    action = .macro(next)
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))

                Button("+ 延时") {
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
                Text("步骤 #\(index + 1)")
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
                KMFormRow(label: "等待延时", palette: palette) {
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
    var onEnableExternalCommands: (() -> Void)? = nil
    var onRecordingStateChanged: ((Bool) -> Void)? = nil

    private enum HoldMode: String, CaseIterable {
        case trigger = "单次触发"
        case `repeat` = "按住连发"
        case continuous = "持续状态"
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
                title: \.rawValue
            )

            switch hold {
            case .trigger(let act):
                ActionEditorView(
                    action: Binding(get: { act }, set: { hold = .trigger($0) }),
                    availableLayers: availableLayers,
                    availableAudioInputs: availableAudioInputs,
                    palette: palette,
                    allowExternalCommands: allowExternalCommands,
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
                    onEnableExternalCommands: onEnableExternalCommands,
                    onRecordingStateChanged: onRecordingStateChanged
                )

                KMCheckboxRow(
                    title: "按下立即触发首拍（无单击绑定时 0ms 瞬发）",
                    isOn: Binding<Bool>(
                        get: { fireOnDown },
                        set: { hold = .repeat(act, fireOnDown: $0, delayMs: delayMs, intervalMs: intervalMs) }
                    ),
                    palette: palette
                )

                KMCheckboxRow(
                    title: "自定义连发起连延时与间隔",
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
                            Text("起连")
                                .font(KM.TypeScale.caption(.medium))
                                .foregroundStyle(palette.inkSecondary)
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
                            Text("间隔")
                                .font(KM.TypeScale.caption(.medium))
                                .foregroundStyle(palette.inkSecondary)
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

    private enum ContinuousKind: String, CaseIterable {
        case movePointer = "平滑移动光标"
        case smoothScroll = "平滑滚屏"
        case voicePushToTalk = "按住语音说话 (PTT)"
        case holdChord = "按住组合键"
        case peekOverview = "按住预览总览"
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
            KMFormRow(label: "持续类型", palette: palette) {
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
                    title: \.rawValue
                )
            }

            switch current {
            case .movePointer(let dir, let profile):
                KMFormRow(label: "移动方向", palette: palette) {
                    KMSegmentedControl(
                        options: [Direction2D.up, .down, .left, .right],
                        selection: Binding<Direction2D>(
                            get: { dir },
                            set: { hold = .continuous(.movePointer($0, profile: profile)) }
                        ),
                        palette: palette
                    ) { "指针 \($0.symbol)" }
                }

                if profile != defaultMotion.pointer {
                    HStack {
                        Text("此键使用独立速度曲线（极速 \(Int(profile.maxSpeedPtPerSec)) pt/s）")
                            .font(KM.TypeScale.micro(.regular, mono: true))
                            .foregroundStyle(palette.inkMuted)
                        Spacer()
                        Button("恢复跟随全局") {
                            hold = .continuous(.movePointer(dir, profile: defaultMotion.pointer))
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    }
                }

            case .smoothScroll(let dir, let profile):
                KMFormRow(label: "滚动方向", palette: palette) {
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
                        Text("此键使用独立滚轮曲线（极速 \(Int(profile.maxSpeedPxPerSec)) px/s）")
                            .font(KM.TypeScale.micro(.regular, mono: true))
                            .foregroundStyle(palette.inkMuted)
                        Spacer()
                        Button("恢复跟随全局") {
                            hold = .continuous(.smoothScroll(dir, profile: defaultMotion.scroll))
                        }
                        .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                    }
                }

            case .voicePushToTalk(let chord):
                KMFormRow(label: "PTT 热键", palette: palette) {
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
                KMFormRow(label: "按住热键", palette: palette) {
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
