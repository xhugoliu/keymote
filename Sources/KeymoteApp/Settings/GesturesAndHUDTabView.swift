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

    // MARK: - 0. Interface Language (Runtime UserDefaults Preference)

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

    // MARK: - 1. HUD Status Pill Position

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

    // MARK: - 2. Global 1KRO Timing & Motion Curves Tab
}

/// Dedicated 「手感与时序」 tab: global 1KRO gesture timing thresholds and pointer/scroll speed curves.
struct InputAndTimingTabView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let palette: KM.PopoverPalette

    var body: some View {
        VStack(spacing: 0) {
            KMPageHeader(
                title: L10n.tr("inputTab.title"),
                subtitle: L10n.tr("inputTab.subtitle"),
                palette: palette
            )

            KMScrollView(palette: palette) {
                VStack(alignment: .leading, spacing: KM.Space.lg) {
                    timingCard
                    motionCurvesCard
                }
                .padding(.horizontal, KM.Space.xl)
                .padding(.vertical, KM.Space.lg)
            }
        }
    }

    private var timingCard: some View {
        let timing = viewModel.draft.keymap.timing

        return KMSectionCard(
            title: L10n.tr("gesturesTab.timing.title"),
            subtitle: L10n.tr("gesturesTab.timing.subtitle"),
            palette: palette,
            headerAccessory: {
                Button(L10n.tr("gesturesTab.restoreDefault")) {
                    viewModel.mutate { $0.keymap.timing = TimingConfig() }
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .disabled(timing == TimingConfig())
            }
        ) {
            VStack(spacing: KM.Space.sm) {
                msSliderRow(L10n.tr("gesturesTab.timing.holdMs"), value: timing.holdMs, range: 120...600, step: 10) { val in
                    viewModel.mutate(coalesceKey: "timing.holdMs") { $0.keymap.timing.holdMs = val }
                }
                msSliderRow(L10n.tr("gesturesTab.timing.doubleTapMs"), value: timing.doubleTapWindowMs, range: 120...450, step: 10) { val in
                    viewModel.mutate(coalesceKey: "timing.doubleTap") { $0.keymap.timing.doubleTapWindowMs = val }
                }
                msSliderRow(L10n.tr("gesturesTab.timing.repeatDelayMs"), value: timing.repeatDelayMs, range: 100...600, step: 10) { val in
                    viewModel.mutate(coalesceKey: "timing.repeatDelay") { $0.keymap.timing.repeatDelayMs = val }
                }
                msSliderRow(L10n.tr("gesturesTab.timing.repeatIntervalMs"), value: timing.repeatIntervalMs, range: 20...200, step: 5) { val in
                    viewModel.mutate(coalesceKey: "timing.repeatInterval") { $0.keymap.timing.repeatIntervalMs = val }
                }
                msSliderRow(L10n.tr("gesturesTab.timing.transientMs"), value: timing.transientTimeoutMs, range: 500...5000, step: 100) { val in
                    viewModel.mutate(coalesceKey: "timing.transient") { $0.keymap.timing.transientTimeoutMs = val }
                }
                msSliderRow(L10n.tr("gesturesTab.timing.prefixHintMs"), value: timing.prefixHintDelayMs, range: 0...800, step: 20) { val in
                    viewModel.mutate(coalesceKey: "timing.prefixHint") { $0.keymap.timing.prefixHintDelayMs = val }
                }

                Rectangle()
                    .fill(palette.line)
                    .frame(height: KM.Stroke.hairline)

                HStack(spacing: KM.Space.md) {
                    KMCheckboxRow(
                        title: L10n.tr("gesturesTab.timing.overlayIdle"),
                        isOn: Binding<Bool>(
                            get: { timing.overlayIdleTimeoutMs > 0 },
                            set: { enabled in
                                viewModel.mutate { $0.keymap.timing.overlayIdleTimeoutMs = enabled ? 30_000 : 0 }
                            }
                        ),
                        palette: palette,
                        font: KM.TypeScale.label(.regular)
                    )

                    Spacer()

                    if timing.overlayIdleTimeoutMs > 0 {
                        KMStepperPill(
                            value: Binding<Int>(
                                get: { max(5, timing.overlayIdleTimeoutMs / 1000) },
                                set: { sec in
                                    viewModel.mutate(coalesceKey: "timing.overlayIdle") {
                                        $0.keymap.timing.overlayIdleTimeoutMs = sec * 1000
                                    }
                                }
                            ),
                            range: 5...180,
                            step: 5,
                            unit: L10n.tr("gesturesTab.unit.sec"),
                            palette: palette
                        )
                    }
                }
            }
        }
    }

    // MARK: - 3. Motion Curves

    private var motionCurvesCard: some View {
        let motion = viewModel.draft.motion

        return KMSectionCard(
            title: L10n.tr("gesturesTab.motion.title"),
            subtitle: L10n.tr("gesturesTab.motion.subtitle"),
            palette: palette,
            headerAccessory: {
                Button(L10n.tr("gesturesTab.restoreDefault")) {
                    viewModel.mutate { $0.updateGlobalMotion(.default) }
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .disabled(motion == .default)
            }
        ) {
            HStack(alignment: .top, spacing: KM.Space.lg) {
                VStack(alignment: .leading, spacing: KM.Space.sm) {
                    Text(L10n.tr("gesturesTab.motion.pointerTitle"))
                        .font(KM.TypeScale.label(.semibold))
                        .foregroundStyle(palette.inkPrimary)

                    curvePreviewCanvas(
                        start: motion.pointer.startSpeedPtPerSec,
                        maxVal: motion.pointer.maxSpeedPtPerSec,
                        ramp: motion.pointer.rampDurationSec,
                        exponent: motion.pointer.accelerationExponent,
                        ceiling: 2400,
                        unit: "pt/s"
                    )

                    doubleSliderRow(L10n.tr("gesturesTab.motion.initialNudge"), value: motion.pointer.initialNudgePt, range: 0...24, step: 1, format: "%.0f pt") { v in
                        updateMotion("motion.p.nudge") { $0.pointer.initialNudgePt = v }
                    }
                    doubleSliderRow(L10n.tr("gesturesTab.motion.startSpeed"), value: motion.pointer.startSpeedPtPerSec, range: 40...800, step: 20, format: "%.0f pt/s") { v in
                        updateMotion("motion.p.start") {
                            $0.pointer.startSpeedPtPerSec = v
                            if $0.pointer.maxSpeedPtPerSec < v { $0.pointer.maxSpeedPtPerSec = v }
                        }
                    }
                    doubleSliderRow(L10n.tr("gesturesTab.motion.maxSpeed"), value: motion.pointer.maxSpeedPtPerSec, range: 200...2400, step: 50, format: "%.0f pt/s") { v in
                        updateMotion("motion.p.max") {
                            $0.pointer.maxSpeedPtPerSec = max(v, $0.pointer.startSpeedPtPerSec)
                        }
                    }
                    doubleSliderRow(L10n.tr("gesturesTab.motion.rampTime"), value: motion.pointer.rampDurationSec, range: 0.1...1.5, step: 0.05, format: "%.2f s") { v in
                        updateMotion("motion.p.ramp") { $0.pointer.rampDurationSec = v }
                    }
                    doubleSliderRow(L10n.tr("gesturesTab.motion.exponent"), value: motion.pointer.accelerationExponent, range: 0.5...3.0, step: 0.1, format: "%.1f") { v in
                        updateMotion("motion.p.exp") { $0.pointer.accelerationExponent = v }
                    }
                }
                .frame(maxWidth: .infinity)

                Rectangle()
                    .fill(palette.line)
                    .frame(width: KM.Stroke.hairline)

                VStack(alignment: .leading, spacing: KM.Space.sm) {
                    HStack {
                        Text(L10n.tr("gesturesTab.motion.scrollTitle"))
                            .font(KM.TypeScale.label(.semibold))
                            .foregroundStyle(palette.inkPrimary)
                        Spacer()
                        KMCheckboxRow(
                            title: L10n.tr("gesturesTab.motion.invertScroll"),
                            isOn: Binding<Bool>(
                                get: { motion.scroll.invertDirection },
                                set: { inv in updateMotion("motion.s.invert") { $0.scroll.invertDirection = inv } }
                            ),
                            palette: palette
                        )
                    }

                    curvePreviewCanvas(
                        start: motion.scroll.startSpeedPxPerSec,
                        maxVal: motion.scroll.maxSpeedPxPerSec,
                        ramp: motion.scroll.rampDurationSec,
                        exponent: motion.scroll.accelerationExponent,
                        ceiling: 2400,
                        unit: "px/s"
                    )

                    doubleSliderRow(L10n.tr("gesturesTab.motion.initialNudge"), value: motion.scroll.initialNudgePx, range: 0...60, step: 2, format: "%.0f px") { v in
                        updateMotion("motion.s.nudge") { $0.scroll.initialNudgePx = v }
                    }
                    doubleSliderRow(L10n.tr("gesturesTab.motion.startSpeed"), value: motion.scroll.startSpeedPxPerSec, range: 60...1000, step: 20, format: "%.0f px/s") { v in
                        updateMotion("motion.s.start") {
                            $0.scroll.startSpeedPxPerSec = v
                            if $0.scroll.maxSpeedPxPerSec < v { $0.scroll.maxSpeedPxPerSec = v }
                        }
                    }
                    doubleSliderRow(L10n.tr("gesturesTab.motion.maxSpeed"), value: motion.scroll.maxSpeedPxPerSec, range: 200...2400, step: 50, format: "%.0f px/s") { v in
                        updateMotion("motion.s.max") {
                            $0.scroll.maxSpeedPxPerSec = max(v, $0.scroll.startSpeedPxPerSec)
                        }
                    }
                    doubleSliderRow(L10n.tr("gesturesTab.motion.rampTime"), value: motion.scroll.rampDurationSec, range: 0.1...1.5, step: 0.05, format: "%.2f s") { v in
                        updateMotion("motion.s.ramp") { $0.scroll.rampDurationSec = v }
                    }
                    doubleSliderRow(L10n.tr("gesturesTab.motion.exponent"), value: motion.scroll.accelerationExponent, range: 0.5...3.0, step: 0.1, format: "%.1f") { v in
                        updateMotion("motion.s.exp") { $0.scroll.accelerationExponent = v }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func curvePreviewCanvas(
        start: Double,
        maxVal: Double,
        ramp: Double,
        exponent: Double,
        ceiling: Double,
        unit: String
    ) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                .fill(palette.canvas)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Radius.sm, style: .continuous)
                        .strokeBorder(palette.line, lineWidth: KM.Stroke.hairline)
                )

            Canvas { ctx, size in
                let pad: CGFloat = 10
                let w = max(1, size.width - pad * 2)
                let h = max(1, size.height - pad * 2)
                let totalSec = max(1.0, ramp * 1.35)
                let safeRamp = max(0.05, ramp)

                var grid = Path()
                grid.move(to: CGPoint(x: pad, y: pad + h * 0.5))
                grid.addLine(to: CGPoint(x: pad + w, y: pad + h * 0.5))
                ctx.stroke(grid, with: .color(palette.line), style: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))

                var path = Path()
                let samples = 48
                for i in 0...samples {
                    let frac = Double(i) / Double(samples)
                    let t = frac * totalSec
                    let u = min(1.0, t / safeRamp)
                    let speed = start + (maxVal - start) * pow(u, max(0.1, exponent))
                    let x = pad + CGFloat(frac) * w
                    let y = pad + h - CGFloat(min(1.0, speed / ceiling)) * h
                    if i == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
                ctx.stroke(path, with: .color(palette.inkPrimary), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }

            Text("\(Int(start)) → \(Int(maxVal)) \(unit)")
                .font(KM.TypeScale.micro(.medium, mono: true))
                .foregroundStyle(palette.inkMuted)
                .padding(KM.Space.xs)
        }
        .frame(height: 80)
    }

    private func updateMotion(_ key: String, _ transform: (inout MotionConfig) -> Void) {
        viewModel.mutate(coalesceKey: key) { profile in
            var next = profile.motion
            transform(&next)
            profile.updateGlobalMotion(next)
        }
    }

    private func msSliderRow(
        _ title: String,
        value: Int,
        range: ClosedRange<Int>,
        step: Int,
        onChange: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: KM.Space.sm) {
            Text(title)
                .font(KM.TypeScale.label(.regular))
                .foregroundStyle(palette.inkPrimary)
                .frame(width: 156, alignment: .leading)

            Slider(
                value: Binding<Double>(
                    get: { Double(value) },
                    set: { onChange(Int(($0 / Double(step)).rounded()) * step) }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound)
            )

            Text("\(value) ms")
                .font(KM.TypeScale.caption(.medium, mono: true))
                .foregroundStyle(palette.inkSecondary)
                .frame(width: 58, alignment: .trailing)
        }
    }

    private func doubleSliderRow(
        _ title: String,
        value: Double,
        range: ClosedRange<Double>,
        step: Double,
        format: String,
        onChange: @escaping (Double) -> Void
    ) -> some View {
        HStack(spacing: KM.Space.xs) {
            Text(title)
                .font(KM.TypeScale.caption(.regular))
                .foregroundStyle(palette.inkSecondary)
                .frame(width: 86, alignment: .leading)

            Slider(
                value: Binding<Double>(
                    get: { value },
                    set: { raw in
                        let snapped = (raw / step).rounded() * step
                        let rounded = (snapped * 100).rounded() / 100
                        onChange(rounded)
                    }
                ),
                in: range
            )

            Text(String(format: format, value))
                .font(KM.TypeScale.micro(.medium, mono: true))
                .foregroundStyle(palette.inkSecondary)
                .frame(width: 62, alignment: .trailing)
        }
    }
}
