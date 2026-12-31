import AppKit
import KeymoteCore
import KeymoteMac
import SwiftUI

private struct SendableMonitorBox: @unchecked Sendable {
    let monitor: Any
}

@MainActor
private final class KeyChordRecorderController: ObservableObject {
    @Published var isRecording = false
    @Published var showManualEditor = false
    @Published var tracker = ModifierPeakTracker()

    nonisolated(unsafe) private var eventMonitor: SendableMonitorBox?
    private var onRecordingStateChanged: ((Bool) -> Void)?

    deinit {
        if let box = eventMonitor {
            DispatchQueue.main.async {
                NSEvent.removeMonitor(box.monitor)
            }
        }
    }

    func startRecording(
        allowModifierOnly: Bool,
        onCommit: @escaping (KeyChord) -> Void,
        onStateChanged: ((Bool) -> Void)?
    ) {
        stopRecording()
        self.onRecordingStateChanged = onStateChanged
        tracker.reset()
        isRecording = true
        onStateChanged?(true)

        if let rawMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged], handler: { [weak self] event in
            guard let self else { return event }
            if event.type == .flagsChanged {
                let mods = KeyChordRecorderCodec.modifiers(from: event)
                if let committed = self.tracker.handleFlagsChanged(activeModifiers: mods) {
                    if allowModifierOnly {
                        onCommit(committed)
                        self.stopRecording()
                    }
                }
                return nil
            }

            if event.type == .keyDown {
                if event.keyCode == 0x35 && KeyChordRecorderCodec.modifiers(from: event).isEmpty {
                    self.stopRecording()
                    return nil
                }
                if let key = KeyChordRecorderCodec.keyboardKey(for: CGKeyCode(event.keyCode)) {
                    let mods = KeyChordRecorderCodec.modifiers(from: event)
                    let recorded = self.tracker.handleKeyDown(key: key, activeModifiers: mods)
                    onCommit(recorded)
                    self.stopRecording()
                }
                return nil
            }

            return event
        }) {
            eventMonitor = SendableMonitorBox(monitor: rawMonitor)
        }
    }

    func stopRecording() {
        if let box = eventMonitor {
            NSEvent.removeMonitor(box.monitor)
            eventMonitor = nil
        }
        if isRecording {
            isRecording = false
            tracker.reset()
            onRecordingStateChanged?(false)
        }
    }
}

/// Dual-track macOS shortcut recorder tailored for Keymote:
/// 1. Direct local event recording (`NSEvent.addLocalMonitorForEvents`) capturing exact Left/Right modifiers
///    and pure modifier-only chords via `ModifierPeakTracker` (Peak Latch).
/// 2. Side-toggle modifier chips (`左/右 ⌃⇧⌥⌘`, `fn`) + quick system-intercepted presets (`⌘Tab`, `⌘Space`, `⌃←/→`, `F13-F20`, `Keypad`)
///    so macOS WindowServer-intercepted shortcuts can always be configured cleanly.
struct KeyChordRecorderView: View {
    @Binding var chord: KeyChord
    let palette: KM.PopoverPalette
    var allowModifierOnly: Bool = true
    var onRecordingStateChanged: ((Bool) -> Void)? = nil

    @StateObject private var controller = KeyChordRecorderController()

    var body: some View {
        VStack(alignment: .leading, spacing: KM.Space.xs) {
            HStack(spacing: KM.Space.xs) {
                Button {
                    if controller.isRecording {
                        controller.stopRecording()
                    } else {
                        controller.startRecording(
                            allowModifierOnly: allowModifierOnly,
                            onCommit: { chord = $0 },
                            onStateChanged: onRecordingStateChanged
                        )
                    }
                } label: {
                    HStack(spacing: KM.Space.xs) {
                        Circle()
                            .fill(controller.isRecording ? palette.warning : palette.inkMuted.opacity(0.5))
                            .frame(width: KM.Layout.settingsStatusDotSize, height: KM.Layout.settingsStatusDotSize)

                        Text(recorderDisplayText)
                            .font(KM.TypeScale.label(controller.isRecording ? .medium : .semibold, mono: true))
                            .foregroundStyle(controller.isRecording ? palette.warning : palette.inkPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 0)

                        Text(controller.isRecording ? L10n.tr("recorder.escCancel") : L10n.tr("recorder.record"))
                            .font(KM.TypeScale.micro(.medium, mono: true))
                            .foregroundStyle(palette.inkMuted)
                    }
                    .padding(.horizontal, KM.Space.sm)
                    .frame(height: KM.Layout.settingsControlHeight)
                    .background(
                        RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                            .fill(controller.isRecording ? palette.surface : palette.surfaceRaised)
                            .overlay(
                                RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                    .strokeBorder(
                                        controller.isRecording ? palette.warning : palette.line,
                                        lineWidth: controller.isRecording ? KM.Stroke.regular : KM.Stroke.hairline
                                    )
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                // Quick presets menu for shortcuts intercepted by macOS WindowServer
                Menu {
                    Section(L10n.tr("recorder.section.system")) {
                        presetButton(L10n.tr("recorder.preset.cmdTab"), KeyChord(modifiers: [.leftCommand], key: .tab))
                        presetButton(L10n.tr("recorder.preset.cmdShiftTab"), KeyChord(modifiers: [.leftCommand, .leftShift], key: .tab))
                        presetButton(L10n.tr("recorder.preset.cmdSpace"), KeyChord(modifiers: [.leftCommand], key: .space))
                        presetButton(L10n.tr("recorder.preset.ctrlLeft"), KeyChord(modifiers: [.leftControl], key: .leftArrow))
                        presetButton(L10n.tr("recorder.preset.ctrlRight"), KeyChord(modifiers: [.leftControl], key: .rightArrow))
                        presetButton(L10n.tr("recorder.preset.cmdGrave"), KeyChord(modifiers: [.leftCommand], key: .grave))
                        presetButton(L10n.tr("recorder.preset.cmdQ"), KeyChord(modifiers: [.leftCommand], key: .q))
                        presetButton(L10n.tr("recorder.preset.cmdW"), KeyChord(modifiers: [.leftCommand], key: .w))
                        presetButton(L10n.tr("recorder.preset.cmdH"), KeyChord(modifiers: [.leftCommand], key: .h))
                    }
                    if allowModifierOnly {
                        Divider()
                        Section(L10n.tr("recorder.section.voice")) {
                            presetButton(L10n.tr("recorder.preset.fn"), KeyChord(modifiers: [.fn], key: nil))
                            presetButton(L10n.tr("recorder.preset.leftMod"), KeyChord(modifiers: [.leftControl, .leftShift, .leftCommand], key: nil))
                            presetButton(L10n.tr("recorder.preset.rightMod"), KeyChord(modifiers: [.rightControl, .rightShift, .rightCommand], key: nil))
                            presetButton(L10n.tr("recorder.preset.leftOptSpace"), KeyChord(modifiers: [.leftOption], key: .space))
                            presetButton(L10n.tr("recorder.preset.rightOptSpace"), KeyChord(modifiers: [.rightOption], key: .space))
                        }
                    }
                } label: {
                    Image(systemName: "sparkles")
                        .font(KM.TypeScale.label(.medium))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: KM.Layout.settingsIconButtonSize, height: KM.Layout.settingsIconButtonSize)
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
                .help(L10n.tr("recorder.help.presets"))

                Button {
                    controller.showManualEditor.toggle()
                } label: {
                    Image(systemName: controller.showManualEditor ? "chevron.up" : "slider.horizontal.below.rectangle")
                        .font(KM.TypeScale.label(.medium))
                        .foregroundStyle(controller.showManualEditor ? palette.activeInk : palette.inkSecondary)
                        .frame(width: KM.Layout.settingsIconButtonSize, height: KM.Layout.settingsIconButtonSize)
                        .background(
                            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                .fill(controller.showManualEditor ? palette.activeFill : palette.surfaceRaised)
                                .overlay(
                                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                                        .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                                )
                        )
                }
                .buttonStyle(.plain)
                .help(L10n.tr("recorder.help.manual"))
            }

            if controller.showManualEditor {
                manualEditorPanel
            }
        }
        .onDisappear {
            controller.stopRecording()
        }
    }

    private var recorderDisplayText: String {
        if controller.isRecording {
            if !controller.tracker.peakModifiers.isEmpty {
                return controller.tracker.peakModifiers.map(\.shortSymbol).joined() + " …"
            }
            return allowModifierOnly ? L10n.tr("recorder.promptAny") : L10n.tr("recorder.promptKey")
        }
        return chord.displayLabel
    }

    private var manualEditorPanel: some View {
        VStack(alignment: .leading, spacing: KM.Space.xs) {
            Text(L10n.tr("recorder.manual.modifiers"))
                .font(KM.TypeScale.micro(.medium, mono: true))
                .foregroundStyle(palette.inkMuted)

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: KM.Space.xxs), count: 5),
                spacing: KM.Space.xxs
            ) {
                ForEach(KeyChordRecorderCodec.canonicalModifierOrder, id: \.self) { mod in
                    let active = chord.modifiers.contains(mod)
                    Button {
                        toggleModifier(mod)
                    } label: {
                        Text(mod.shortSymbol)
                            .font(KM.TypeScale.caption(active ? .semibold : .regular, mono: true))
                            .foregroundStyle(active ? palette.activeInk : palette.inkSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, KM.Space.xxs)
                            .background(
                                RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                    .fill(active ? palette.activeFill : palette.surfaceRaised)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: KM.Radius.xs, style: .continuous)
                                            .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            KMFormRow(label: L10n.tr("recorder.manual.mainKey"), palette: palette, labelWidth: 64) {
                let options: [KeyboardKey?] = (allowModifierOnly ? [nil] : []) + KeyboardKey.allCases.map { Optional($0) }
                KMMenuPicker(
                    options: options,
                    selection: Binding<KeyboardKey?>(
                        get: { chord.key },
                        set: { newKey in
                            var next = chord
                            next.key = newKey
                            if next.key == nil && next.modifiers.isEmpty {
                                next.modifiers = [.fn]
                            }
                            chord = next
                        }
                    ),
                    palette: palette
                ) { key in
                    if let key {
                        let label = key.displayLabel
                        let dsl = KeyChordDSL.formatKey(key)
                        return label.lowercased() == dsl.lowercased() ? label : "\(label)  (\(dsl))"
                    }
                    return L10n.tr("recorder.manual.none")
                }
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

    private func presetButton(_ title: String, _ value: KeyChord) -> some View {
        Button(title) {
            controller.stopRecording()
            chord = value
        }
    }

    private func toggleModifier(_ mod: ModifierKey) {
        var next = chord.modifiers
        if let idx = next.firstIndex(of: mod) {
            if next.count == 1 && chord.key == nil {
                return
            }
            next.remove(at: idx)
        } else {
            next.append(mod)
        }
        chord = KeyChord(modifiers: KeyChordRecorderCodec.sortedModifiers(next), key: chord.key)
    }
}
