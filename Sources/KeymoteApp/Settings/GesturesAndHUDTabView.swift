import KeymoteCore
import SwiftUI

struct GesturesAndHUDTabView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let palette: KM.PopoverPalette

    var body: some View {
        VStack(spacing: 0) {
            KMPageHeader(
                title: "手势与外观",
                subtitle: "调整状态胶囊屏幕方位、1KRO 手势时序阈值与光标/滚轮加速曲线。",
                palette: palette
            )

            KMScrollView(palette: palette) {
                VStack(alignment: .leading, spacing: KM.Space.lg) {
                    hudPlacementCard
                    timingCard
                    motionCurvesCard
                }
                .padding(.horizontal, KM.Space.xl)
                .padding(.vertical, KM.Space.lg)
            }
        }
    }

    // MARK: - 1. HUD Status Pill Position

    private var hudPlacementCard: some View {
        let currentPos = viewModel.draft.hud.pillPosition

        return KMSectionCard(
            title: "悬浮状态胶囊位置",
            subtitle: "点击屏幕内 5 个方位之一，即刻在真实屏幕边沿预览胶囊位置。",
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
                    Text("当前方位：\(currentPos.displayLabel)")
                        .font(KM.TypeScale.body(.semibold))
                        .foregroundStyle(palette.inkPrimary)

                    Text("遥控器未连接时，应用自动切层会静默跟层，不会频繁弹出状态胶囊打扰日常工作。")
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
                    .frame(maxWidth: 320)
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

    // MARK: - 2. Global 1KRO Timing Config

    private var timingCard: some View {
        let timing = viewModel.draft.keymap.timing

        return KMSectionCard(
            title: "全局手势时序阈值",
            subtitle: "单键可在「按键与层」中独立覆盖长按或双击阈值。",
            palette: palette,
            headerAccessory: {
                Button("恢复默认") {
                    viewModel.mutate { $0.keymap.timing = TimingConfig() }
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .disabled(timing == TimingConfig())
            }
        ) {
            VStack(spacing: KM.Space.sm) {
                msSliderRow("长按触发阈值", value: timing.holdMs, range: 120...600, step: 10) { val in
                    viewModel.mutate(coalesceKey: "timing.holdMs") { $0.keymap.timing.holdMs = val }
                }
                msSliderRow("双击等待窗口", value: timing.doubleTapWindowMs, range: 120...450, step: 10) { val in
                    viewModel.mutate(coalesceKey: "timing.doubleTap") { $0.keymap.timing.doubleTapWindowMs = val }
                }
                msSliderRow("按住连发起连延时", value: timing.repeatDelayMs, range: 100...600, step: 10) { val in
                    viewModel.mutate(coalesceKey: "timing.repeatDelay") { $0.keymap.timing.repeatDelayMs = val }
                }
                msSliderRow("按住连发间隔", value: timing.repeatIntervalMs, range: 20...200, step: 5) { val in
                    viewModel.mutate(coalesceKey: "timing.repeatInterval") { $0.keymap.timing.repeatIntervalMs = val }
                }
                msSliderRow("临时前缀层超时", value: timing.transientTimeoutMs, range: 500...5000, step: 100) { val in
                    viewModel.mutate(coalesceKey: "timing.transient") { $0.keymap.timing.transientTimeoutMs = val }
                }
                msSliderRow("前缀犹豫提示延时", value: timing.prefixHintDelayMs, range: 0...800, step: 20) { val in
                    viewModel.mutate(coalesceKey: "timing.prefixHint") { $0.keymap.timing.prefixHintDelayMs = val }
                }

                Rectangle()
                    .fill(palette.line)
                    .frame(height: KM.Stroke.hairline)

                HStack(spacing: KM.Space.md) {
                    KMCheckboxRow(
                        title: "浮窗无操作自动退出（总览 / 网格指针 / 虚拟键盘）",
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
                            unit: "秒",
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
            title: "全局光标与平滑滚轮曲线",
            subtitle: "修改后自动同步至所有未做单键特调的方向键与音量滚轮键。",
            palette: palette,
            headerAccessory: {
                Button("恢复默认") {
                    viewModel.mutate { $0.updateGlobalMotion(.default) }
                }
                .buttonStyle(KMMonochromeButtonStyle(palette: palette, compact: true))
                .disabled(motion == .default)
            }
        ) {
            HStack(alignment: .top, spacing: KM.Space.lg) {
                VStack(alignment: .leading, spacing: KM.Space.sm) {
                    Text("光标移动 (Pointer)")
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

                    doubleSliderRow("初推微移", value: motion.pointer.initialNudgePt, range: 0...24, step: 1, format: "%.0f pt") { v in
                        updateMotion("motion.p.nudge") { $0.pointer.initialNudgePt = v }
                    }
                    doubleSliderRow("起始速度", value: motion.pointer.startSpeedPtPerSec, range: 40...800, step: 20, format: "%.0f pt/s") { v in
                        updateMotion("motion.p.start") {
                            $0.pointer.startSpeedPtPerSec = v
                            if $0.pointer.maxSpeedPtPerSec < v { $0.pointer.maxSpeedPtPerSec = v }
                        }
                    }
                    doubleSliderRow("峰值速度", value: motion.pointer.maxSpeedPtPerSec, range: 200...2400, step: 50, format: "%.0f pt/s") { v in
                        updateMotion("motion.p.max") {
                            $0.pointer.maxSpeedPtPerSec = max(v, $0.pointer.startSpeedPtPerSec)
                        }
                    }
                    doubleSliderRow("加速时间", value: motion.pointer.rampDurationSec, range: 0.1...1.5, step: 0.05, format: "%.2f s") { v in
                        updateMotion("motion.p.ramp") { $0.pointer.rampDurationSec = v }
                    }
                    doubleSliderRow("曲线指数", value: motion.pointer.accelerationExponent, range: 0.5...3.0, step: 0.1, format: "%.1f") { v in
                        updateMotion("motion.p.exp") { $0.pointer.accelerationExponent = v }
                    }
                }
                .frame(maxWidth: .infinity)

                Rectangle()
                    .fill(palette.line)
                    .frame(width: KM.Stroke.hairline)

                VStack(alignment: .leading, spacing: KM.Space.sm) {
                    HStack {
                        Text("平滑滚轮 (Scroll)")
                            .font(KM.TypeScale.label(.semibold))
                            .foregroundStyle(palette.inkPrimary)
                        Spacer()
                        KMCheckboxRow(
                            title: "反向滚动",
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

                    doubleSliderRow("初推步距", value: motion.scroll.initialNudgePx, range: 0...60, step: 2, format: "%.0f px") { v in
                        updateMotion("motion.s.nudge") { $0.scroll.initialNudgePx = v }
                    }
                    doubleSliderRow("起始速度", value: motion.scroll.startSpeedPxPerSec, range: 60...1000, step: 20, format: "%.0f px/s") { v in
                        updateMotion("motion.s.start") {
                            $0.scroll.startSpeedPxPerSec = v
                            if $0.scroll.maxSpeedPxPerSec < v { $0.scroll.maxSpeedPxPerSec = v }
                        }
                    }
                    doubleSliderRow("峰值速度", value: motion.scroll.maxSpeedPxPerSec, range: 200...2400, step: 50, format: "%.0f px/s") { v in
                        updateMotion("motion.s.max") {
                            $0.scroll.maxSpeedPxPerSec = max(v, $0.scroll.startSpeedPxPerSec)
                        }
                    }
                    doubleSliderRow("加速时间", value: motion.scroll.rampDurationSec, range: 0.1...1.5, step: 0.05, format: "%.2f s") { v in
                        updateMotion("motion.s.ramp") { $0.scroll.rampDurationSec = v }
                    }
                    doubleSliderRow("曲线指数", value: motion.scroll.accelerationExponent, range: 0.5...3.0, step: 0.1, format: "%.1f") { v in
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
                .frame(width: 140, alignment: .leading)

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
                .frame(width: 58, alignment: .leading)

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
