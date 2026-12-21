import SwiftUI

struct RemoteSchematicView: View {
    @ObservedObject var store: ProbeStore

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                // Silver metallic RC003 remote shell silhouette
                RoundedRectangle(cornerRadius: 42, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.24), Color(white: 0.16)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 42, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 1.5)
                    )
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 6)

                VStack(spacing: 0) {
                    // Mic pinhole + IR indicator hint
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color.black.opacity(0.65))
                            .frame(width: 5, height: 5)
                        Text("RC003")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 16)
                    .padding(.bottom, 12)

                    // Row 1: Power & Voice
                    HStack(spacing: 56) {
                        roundButton(.power, size: 38, icon: "power")
                        roundButton(.voice, size: 38, icon: "mic.fill")
                    }
                    .padding(.bottom, 18)

                    // Middle: 5-way D-pad ring + center OK
                    dpadView
                        .frame(width: 158, height: 158)
                        .padding(.bottom, 22)

                    // Lower 3x2 grid: Left col (Back/Home/Menu), Right col (Vol+/Vol- rocker + TV)
                    HStack(alignment: .top, spacing: 26) {
                        VStack(spacing: 16) {
                            roundButton(.back, size: 46, icon: "arrow.uturn.left")
                            roundButton(.home, size: 46, icon: "house")
                            roundButton(.menu, size: 46, icon: "line.3.horizontal")
                        }
                        VStack(spacing: 16) {
                            volumeRockerView
                            roundButton(.tv, size: 46, icon: "tv")
                        }
                    }

                    Spacer(minLength: 16)

                    // Bottom Type-C hint
                    Capsule()
                        .fill(Color.white.opacity(0.15))
                        .frame(width: 26, height: 4)
                        .padding(.bottom, 10)
                }
            }
            .frame(width: 210, height: 505)

            // Active 3-slot live indicator
            HStack(spacing: 6) {
                ForEach([0, 1, 2] as [Int], id: \.self) { (idx: Int) in
                    let usage: UInt16 = idx < store.activeSlots.count ? store.activeSlots[idx] : 0
                    let label = usage == 0 ? "—" : (RC003Button.byUsage[usage]?.shortLabel ?? String(format: "0x%02X", usage))
                    VStack(spacing: 2) {
                        Text("Slot \(idx)")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text(label)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(usage == 0 ? Color.secondary : Color.green)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(usage == 0 ? Color.secondary.opacity(0.08) : Color.green.opacity(0.16))
                    )
                }
            }
            .frame(width: 210)
        }
    }

    private var dpadView: some View {
        ZStack {
            Circle()
                .fill(Color(white: 0.11))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1.5))

            // 4 cardinal buttons positioned on the ring
            dpadDirectionButton(.up, icon: "chevron.up")
                .offset(y: -52)
            dpadDirectionButton(.down, icon: "chevron.down")
                .offset(y: 52)
            dpadDirectionButton(.left, icon: "chevron.left")
                .offset(x: -52)
            dpadDirectionButton(.right, icon: "chevron.right")
                .offset(x: 52)

            // Center OK button
            roundButton(.ok, size: 62, icon: nil, textOverride: "OK")
        }
    }

    private var volumeRockerView: some View {
        VStack(spacing: 1) {
            rockerHalf(.volUp, icon: "plus", topRounded: true)
            rockerHalf(.volDown, icon: "minus", topRounded: false)
        }
        .frame(width: 46, height: 108)
        .background(
            Capsule().fill(Color(white: 0.10))
        )
        .overlay(
            Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1.2)
        )
    }

    private func rockerHalf(_ button: RC003Button, icon: String, topRounded: Bool) -> some View {
        let state = visualState(for: button)
        return ZStack {
            UnevenRoundedRectangle(
                topLeadingRadius: topRounded ? 23 : 2,
                bottomLeadingRadius: topRounded ? 2 : 23,
                bottomTrailingRadius: topRounded ? 2 : 23,
                topTrailingRadius: topRounded ? 23 : 2
            )
            .fill(state.fill)
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: topRounded ? 23 : 2,
                    bottomLeadingRadius: topRounded ? 2 : 23,
                    bottomTrailingRadius: topRounded ? 2 : 23,
                    topTrailingRadius: topRounded ? 23 : 2
                )
                .strokeBorder(state.stroke, lineWidth: state.strokeWidth)
            )
            VStack(spacing: 1) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(state.foreground)
                if let badge = slotBadge(for: button) {
                    Text(badge)
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(.black)
                }
            }
        }
        .frame(width: 44, height: 53)
    }

    private func dpadDirectionButton(_ button: RC003Button, icon: String) -> some View {
        let state = visualState(for: button)
        return ZStack {
            Circle()
                .fill(state.fill)
                .overlay(Circle().strokeBorder(state.stroke, lineWidth: state.strokeWidth))
            VStack(spacing: 0) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(state.foreground)
                if let badge = slotBadge(for: button) {
                    Text(badge)
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(.black)
                }
            }
        }
        .frame(width: 42, height: 42)
    }

    private func roundButton(
        _ button: RC003Button,
        size: CGFloat,
        icon: String?,
        textOverride: String? = nil
    ) -> some View {
        let state = visualState(for: button)
        return ZStack {
            Circle()
                .fill(state.fill)
                .overlay(Circle().strokeBorder(state.stroke, lineWidth: state.strokeWidth))
            VStack(spacing: 1) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: size * 0.34, weight: .semibold))
                        .foregroundStyle(state.foreground)
                } else if let textOverride {
                    Text(textOverride)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(state.foreground)
                }
                if let badge = slotBadge(for: button) {
                    Text(badge)
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(.black)
                }
            }
        }
        .frame(width: size, height: size)
    }

    private func slotBadge(for button: RC003Button) -> String? {
        guard let idx = store.activeSlots.firstIndex(of: button.usage) else { return nil }
        return "S\(idx)"
    }

    private func visualState(for button: RC003Button) -> (fill: Color, stroke: Color, strokeWidth: CGFloat, foreground: Color) {
        let isPressed = store.activeButtons.contains(button)
        let isTarget = store.guidedTargetButtons.contains(button)
        let singleDone = store.singleKeyStats[button]?.passed ?? false

        if isPressed {
            return (Color.green, Color.white, 2.2, .black)
        }
        if isTarget {
            return (
                Color.accentColor.opacity(store.pulseHighlight ? 0.58 : 0.24),
                Color.accentColor,
                store.pulseHighlight ? 2.6 : 1.5,
                .white
            )
        }
        if store.stage == .singleKey && singleDone {
            return (Color.green.opacity(0.22), Color.green.opacity(0.65), 1.3, .white)
        }
        return (Color(white: 0.14), Color.white.opacity(0.18), 1.0, .white.opacity(0.88))
    }
}
