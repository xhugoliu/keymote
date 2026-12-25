import KeymoteCore
import SwiftUI

/// Shared visual design tokens aligned with Clickey's full-screen overlay language
/// (`#000000` translucent dark mask, crisp `1px` white hairlines, high-contrast white type)
/// so Phase 3's built-in grid pointer reuses the exact same overlay chrome.
enum OverlayTheme {
    static let maskOpacity: Double = 0.56
    static let cardFill = Color(white: 0.08).opacity(0.84)
    static let cardEmptyFill = Color(white: 0.07).opacity(0.56)
    static let hairline = Color.white.opacity(0.18)
    static let hairlineMuted = Color.white.opacity(0.09)
    static let wellFill = Color.white.opacity(0.07)
    static let wellBoundFill = Color.white.opacity(0.12)
    static let textPrimary = Color.white.opacity(0.95)
    static let textSecondary = Color.white.opacity(0.58)
    static let textMuted = Color.white.opacity(0.28)
    static let leaderLine = Color.white.opacity(0.28)
    static let leaderLineEmpty = Color.white.opacity(0.12)
}

/// Full-screen non-activating Overview (`总览`) overlay:
/// Clickey-style translucent dark backdrop + SayAll-inspired centered RC003 silhouette
/// with 13 expanded 3-gesture cards (单击 / 双击 / 按住) linked by Bézier leader lines,
/// covering both regular Layers (`层`) and built-in Tools (`工具`).
struct OverviewOverlayView: View {
    @ObservedObject var viewModel: AppViewModel

    // Logical design canvas (uniformly scaled to any display resolution)
    private static let canvasWidth: CGFloat = 1160
    private static let canvasHeight: CGFloat = 700
    private static let cardWidth: CGFloat = 344
    private static let leftCardX: CGFloat = 24
    private static let rightCardX: CGFloat = 792

    private static let leftKeys: [KeyID] = [.power, .up, .left, .back, .home, .menu]
    private static let rightKeys: [KeyID] = [.voice, .right, .ok, .down, .volUp, .volDown, .tv]

    var body: some View {
        let hud = viewModel.snapshot.hud
        let accent = Color(hex: hud.overviewAccentHex ?? hud.activeLayerAccentHex) ?? .green

        ZStack {
            // 1. Clickey-style full-screen translucent dark mask + subtle center vignette
            Color.black.opacity(OverlayTheme.maskOpacity)
                .ignoresSafeArea()

            RadialGradient(
                colors: [Color.black.opacity(0.16), Color.black.opacity(0.38)],
                center: .center,
                startRadius: 120,
                endRadius: 900
            )
            .ignoresSafeArea()

            // 2. Responsive scaled stage
            GeometryReader { geo in
                let padX: CGFloat = 40
                let padY: CGFloat = 24
                let headerHeight: CGFloat = hud.overviewSubtitle != nil ? 78 : 56
                let footerHeight: CGFloat = 34
                let availW = max(320, geo.size.width - padX * 2)
                let availH = max(240, geo.size.height - padY * 2 - headerHeight - footerHeight)
                let scale = min(availW / Self.canvasWidth, availH / Self.canvasHeight, 1.08)

                VStack(spacing: 10) {
                    topBar(hud: hud, accent: accent)
                        .frame(height: headerHeight)

                    Spacer(minLength: 0)

                    diagramStage(hud: hud, accent: accent)
                        .frame(width: Self.canvasWidth, height: Self.canvasHeight)
                        .scaleEffect(scale)
                        .frame(width: Self.canvasWidth * scale, height: Self.canvasHeight * scale)

                    Spacer(minLength: 0)

                    footerBar(hud: hud)
                        .frame(height: footerHeight)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, padX)
                .padding(.vertical, padY)
            }
        }
        .animation(.easeOut(duration: 0.10), value: hud.overviewTarget)
        .animation(.easeOut(duration: 0.08), value: hud.pressedKey)
    }

    // MARK: - Top & Footer Chrome (Clickey pill styling)

    private func topBar(hud: HUDSnapshot, accent: Color) -> some View {
        let activeLayerColor = Color(hex: hud.activeLayerAccentHex) ?? .green
        let statusPillText: String = {
            switch hud.overviewTarget {
            case .tool:
                return "工具 · 全量接管"
            case .layer(let targetID):
                if targetID == hud.activeLayerID {
                    return hud.source.badgeText
                }
                return "预览 · OK 切入"
            }
        }()

        return VStack(spacing: 6) {
            HStack(spacing: 12) {
                // App identity
                HStack(spacing: 8) {
                    Image(systemName: "av.remote.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("总览")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(OverlayTheme.textPrimary)
                    Text("RC003")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(OverlayTheme.textSecondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.black.opacity(0.45))
                        .overlay(Capsule().strokeBorder(OverlayTheme.hairline, lineWidth: 1))
                )

                // Unified Layer Tabs + Tool Tabs
                HStack(spacing: 5) {
                    ForEach(hud.availableLayers) { layer in
                        let isSelected = hud.overviewTarget == .layer(layer.id)
                        let isActiveUnderlying = layer.id == hud.activeLayerID
                        let tabAccent = Color(hex: layer.accentHex) ?? accent

                        HStack(spacing: 6) {
                            if isSelected || isActiveUnderlying {
                                Circle()
                                    .fill(isSelected ? tabAccent : activeLayerColor.opacity(0.75))
                                    .frame(width: isSelected ? 7 : 5, height: isSelected ? 7 : 5)
                            }
                            Text(layer.name)
                                .font(.system(size: 13, weight: isSelected ? .semibold : .medium, design: .rounded))
                                .foregroundStyle(isSelected ? Color.white : OverlayTheme.textSecondary)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            Capsule(style: .continuous)
                                .fill(isSelected ? tabAccent.opacity(0.24) : Color.clear)
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(isSelected ? tabAccent.opacity(0.78) : Color.clear, lineWidth: 1)
                                )
                        )
                    }

                    if !hud.availableTools.isEmpty {
                        Rectangle()
                            .fill(OverlayTheme.hairline)
                            .frame(width: 1, height: 18)
                            .padding(.horizontal, 4)

                        ForEach(hud.availableTools) { tool in
                            let isSelected = hud.overviewTarget == .tool(tool.id)
                            let toolAccent = Color(hex: tool.accentHex) ?? accent

                            HStack(spacing: 5) {
                                Image(systemName: tool.symbolName)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(isSelected ? toolAccent : OverlayTheme.textSecondary)
                                Text(tool.name)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium, design: .rounded))
                                    .foregroundStyle(isSelected ? Color.white : OverlayTheme.textSecondary)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(isSelected ? toolAccent.opacity(0.24) : Color.clear)
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(isSelected ? toolAccent.opacity(0.78) : Color.clear, lineWidth: 1)
                                    )
                            )
                        }
                    }
                }
                .padding(4)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.black.opacity(0.45))
                        .overlay(Capsule().strokeBorder(OverlayTheme.hairline, lineWidth: 1))
                )

                // Source / mode indicator pill
                Text(statusPillText)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule(style: .continuous)
                            .fill(accent.opacity(0.16))
                            .overlay(Capsule().strokeBorder(accent.opacity(0.45), lineWidth: 1))
                    )
            }
            .shadow(color: .black.opacity(0.45), radius: 10, y: 3)

            if let subtitle = hud.overviewSubtitle {
                Text(subtitle)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(OverlayTheme.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 3)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.black.opacity(0.36))
                            .overlay(Capsule().strokeBorder(OverlayTheme.hairlineMuted, lineWidth: 0.8))
                    )
            }
        }
    }

    private func footerBar(hud: HUDSnapshot) -> some View {
        let hint: String = {
            if hud.isOverviewInteractive {
                switch hud.overviewTarget {
                case .tool:
                    return "←/→ 或 音± 切换 · ↑/↓ 跳回层 · OK 直接启动「\(hud.overviewTitle)」 · 返回/电源 关闭"
                case .layer(let targetID):
                    if targetID == hud.activeLayerID {
                        return "←/→ 或 音± 切换 · ↑/↓ 跳至工具 · 返回/电源 关闭总览"
                    }
                    return "←/→ 或 音± 切换 · ↑/↓ 跳至工具 · OK 切至「\(hud.overviewTitle)」 · 返回/电源 关闭"
                }
            }
            if case .transient = hud.source {
                return "按下目标键执行命令 · 按未绑定键或等待超时自动关闭"
            }
            return "长按电源打开总览 · 可查阅并切入全部层与工具"
        }()

        return Text(hint)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(OverlayTheme.textSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.black.opacity(0.42))
                    .overlay(Capsule().strokeBorder(OverlayTheme.hairlineMuted, lineWidth: 1))
            )
    }

    // MARK: - Main Stage: Bézier Connectors + Center RC003 + 13 Expanded Cards

    private func diagramStage(hud: HUDSnapshot, accent: Color) -> some View {
        ZStack(alignment: .topLeading) {
            // Layer 1: Smooth non-crossing Bézier leader lines
            Canvas { context, _ in
                for (idx, key) in Self.leftKeys.enumerated() {
                    let from = buttonAnchor(for: key)
                    let to = CGPoint(x: Self.leftCardX + Self.cardWidth, y: leftCardCenterY(index: idx))
                    drawLeaderLine(
                        in: &context,
                        from: from,
                        to: to,
                        isPressed: hud.pressedKey == key,
                        isBound: hud.keySummaries[key] != nil,
                        accent: accent
                    )
                }
                for (idx, key) in Self.rightKeys.enumerated() {
                    let from = buttonAnchor(for: key)
                    let to = CGPoint(x: Self.rightCardX, y: rightCardCenterY(index: idx))
                    drawLeaderLine(
                        in: &context,
                        from: from,
                        to: to,
                        isPressed: hud.pressedKey == key,
                        isBound: hud.keySummaries[key] != nil,
                        accent: accent
                    )
                }
            }
            .frame(width: Self.canvasWidth, height: Self.canvasHeight)

            // Layer 2: Center RC003 silhouette
            RC003OverlayRemoteBody(hud: hud, accent: accent)
                .position(x: Self.canvasWidth / 2, y: 350)

            // Layer 3: Left 6 expanded gesture cards
            ForEach(Array(Self.leftKeys.enumerated()), id: \.element) { idx, key in
                ExpandedKeyGestureCard(
                    key: key,
                    summary: hud.keySummaries[key],
                    isPressed: hud.pressedKey == key,
                    accent: accent
                )
                .frame(width: Self.cardWidth, height: 92)
                .position(x: Self.leftCardX + Self.cardWidth / 2, y: leftCardCenterY(index: idx))
            }

            // Layer 4: Right 7 expanded gesture cards
            ForEach(Array(Self.rightKeys.enumerated()), id: \.element) { idx, key in
                ExpandedKeyGestureCard(
                    key: key,
                    summary: hud.keySummaries[key],
                    isPressed: hud.pressedKey == key,
                    accent: accent
                )
                .frame(width: Self.cardWidth, height: 84)
                .position(x: Self.rightCardX + Self.cardWidth / 2, y: rightCardCenterY(index: idx))
            }
        }
    }

    private func leftCardCenterY(index: Int) -> CGFloat {
        // 6 cards, height 92, spacing 18 -> total 642, centered around 350 (top 29)
        let cardH: CGFloat = 92
        let spacing: CGFloat = 18
        let top: CGFloat = 29
        return top + CGFloat(index) * (cardH + spacing) + cardH / 2
    }

    private func rightCardCenterY(index: Int) -> CGFloat {
        // 7 cards, height 84, spacing 12 -> total 660, centered around 350 (top 20)
        let cardH: CGFloat = 84
        let spacing: CGFloat = 12
        let top: CGFloat = 20
        return top + CGFloat(index) * (cardH + spacing) + cardH / 2
    }

    /// Exact physical button coordinates on the centered 182×512 RC003 body (center at (580, 350), top at y=94).
    private func buttonAnchor(for key: KeyID) -> CGPoint {
        let cx = Self.canvasWidth / 2 // 580
        switch key {
        case .power:   return CGPoint(x: cx - 44, y: 149)
        case .voice:   return CGPoint(x: cx + 44, y: 149)
        case .up:      return CGPoint(x: cx,      y: 209)
        case .left:    return CGPoint(x: cx - 44, y: 253)
        case .ok:      return CGPoint(x: cx,      y: 253)
        case .right:   return CGPoint(x: cx + 46, y: 248)
        case .down:    return CGPoint(x: cx,      y: 297)
        case .back:    return CGPoint(x: cx - 36, y: 365)
        case .home:    return CGPoint(x: cx - 36, y: 423)
        case .menu:    return CGPoint(x: cx - 36, y: 481)
        case .volUp:   return CGPoint(x: cx + 36, y: 368)
        case .volDown: return CGPoint(x: cx + 36, y: 419)
        case .tv:      return CGPoint(x: cx + 36, y: 481)
        default:       return CGPoint(x: cx,      y: 350)
        }
    }

    private func drawLeaderLine(
        in context: inout GraphicsContext,
        from: CGPoint,
        to: CGPoint,
        isPressed: Bool,
        isBound: Bool,
        accent: Color
    ) {
        let dx = to.x - from.x
        var path = Path()
        path.move(to: from)
        path.addCurve(
            to: to,
            control1: CGPoint(x: from.x + dx * 0.48, y: from.y),
            control2: CGPoint(x: to.x - dx * 0.42, y: to.y)
        )

        let strokeColor: Color = if isPressed {
            accent
        } else if isBound {
            OverlayTheme.leaderLine
        } else {
            OverlayTheme.leaderLineEmpty
        }

        context.stroke(
            path,
            with: .color(strokeColor),
            style: StrokeStyle(lineWidth: isPressed ? 2.0 : 1.0, lineCap: .round)
        )

        // Subtle endpoint dots
        let dotR: CGFloat = isPressed ? 3.5 : 2.3
        let startDot = Path(ellipseIn: CGRect(x: from.x - dotR, y: from.y - dotR, width: dotR * 2, height: dotR * 2))
        let endDot = Path(ellipseIn: CGRect(x: to.x - dotR, y: to.y - dotR, width: dotR * 2, height: dotR * 2))
        context.fill(startDot, with: .color(strokeColor))
        context.fill(endDot, with: .color(strokeColor))
    }
}

// MARK: - Expanded 3-Gesture Card (SayAll style in Clickey dark glass aesthetic)

private struct ExpandedKeyGestureCard: View {
    let key: KeyID
    let summary: HUDKeySlotSummary?
    let isPressed: Bool
    let accent: Color

    private var descriptor: RC003KeyDescriptor? {
        RC003HardwareSpec.descriptorByKey[key]
    }

    private var isBound: Bool {
        summary != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Card header: key symbol + full name + hold mode badge
            HStack(spacing: 6) {
                Image(systemName: descriptor?.symbolName ?? "circle")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isPressed ? accent : (isBound ? OverlayTheme.textPrimary : OverlayTheme.textSecondary))
                    .frame(width: 14)

                Text(fullKeyName)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(isBound || isPressed ? OverlayTheme.textPrimary : OverlayTheme.textSecondary)

                Spacer(minLength: 4)

                if let holdMode = summary?.holdMode, let holdLabel = summary?.holdLabel {
                    Text("按住\(holdMode.badgeLabel) · \(holdLabel)")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .lineLimit(1)
                        .foregroundStyle(accent.opacity(0.95))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            Capsule(style: .continuous)
                                .fill(accent.opacity(0.16))
                                .overlay(Capsule().strokeBorder(accent.opacity(0.35), lineWidth: 0.8))
                        )
                } else if !isBound {
                    Text("未绑定")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(OverlayTheme.textMuted)
                }
            }

            // 3 expanded gesture slots: 单击 / 双击 / 长按(按住)
            HStack(spacing: 6) {
                gestureWell(title: "单击", value: summary?.tapLabel)
                gestureWell(title: "双击", value: summary?.doubleTapLabel)
                gestureWell(title: holdColumnTitle, value: summary?.holdLabel)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isPressed ? accent.opacity(0.18) : (isBound ? OverlayTheme.cardFill : OverlayTheme.cardEmptyFill))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            isPressed ? accent : (isBound ? OverlayTheme.hairline : OverlayTheme.hairlineMuted),
                            lineWidth: isPressed ? 1.5 : 1.0
                        )
                )
        )
        .shadow(color: .black.opacity(isBound || isPressed ? 0.36 : 0.16), radius: 8, y: 3)
    }

    private func gestureWell(title: String, value: String?) -> some View {
        let hasValue = value != nil && !(value?.isEmpty ?? true)
        return VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(hasValue ? OverlayTheme.textSecondary : OverlayTheme.textMuted)
            Text(value ?? "无动作")
                .font(.system(size: 11, weight: hasValue ? .semibold : .regular, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .foregroundStyle(hasValue ? accent : OverlayTheme.textMuted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(hasValue ? OverlayTheme.wellBoundFill : OverlayTheme.wellFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(
                            hasValue ? accent.opacity(0.28) : Color.white.opacity(0.05),
                            lineWidth: 0.7
                        )
                )
        )
    }

    private var holdColumnTitle: String {
        switch summary?.holdMode {
        case .continuous: return "按住 (持续)"
        case .repeat: return "按住 (连发)"
        case .trigger, nil: return "长按"
        }
    }

    private var fullKeyName: String {
        switch key {
        case .power: return "电源键"
        case .voice: return "语音键"
        case .up: return "上键"
        case .down: return "下键"
        case .left: return "左键"
        case .right: return "右键"
        case .ok: return "确认键"
        case .back: return "返回键"
        case .home: return "主页键"
        case .menu: return "菜单键"
        case .volUp: return "音量 +"
        case .volDown: return "音量 -"
        case .tv: return "TV 键"
        default: return descriptor?.shortLabel ?? key.rawValue
        }
    }
}

// MARK: - Centered Metallic RC003 Silhouette (182 × 512)

private struct RC003OverlayRemoteBody: View {
    let hud: HUDSnapshot
    let accent: Color

    var body: some View {
        ZStack {
            // Anodized dark-titanium metallic shell
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(white: 0.30),
                            Color(white: 0.21),
                            Color(white: 0.16),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.32), Color.white.opacity(0.10)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.2
                        )
                )
                .shadow(color: .black.opacity(0.65), radius: 24, y: 10)

            VStack(spacing: 0) {
                // Mic pinhole
                Circle()
                    .fill(Color.black.opacity(0.75))
                    .frame(width: 5, height: 5)
                    .padding(.top, 16)
                    .padding(.bottom, 16)

                // Top row: Power & Voice (center y ≈ 62 from top of body -> 94+62=156)
                HStack(spacing: 52) {
                    roundKey(.power, size: 36, icon: "power")
                    roundKey(.voice, size: 36, icon: "mic.fill")
                }
                .padding(.bottom, 18)

                // 5-way D-pad ring (136×136, center y ≈ 172 from top -> 94+172=266)
                dpadRing
                    .frame(width: 136, height: 136)
                    .padding(.bottom, 22)

                // Lower 3×2 grid
                HStack(alignment: .top, spacing: 28) {
                    VStack(spacing: 14) {
                        roundKey(.back, size: 44, icon: "arrow.uturn.left")
                        roundKey(.home, size: 44, icon: "house")
                        roundKey(.menu, size: 44, icon: "line.3.horizontal")
                    }
                    VStack(spacing: 14) {
                        volumeRocker
                        roundKey(.tv, size: 44, icon: "tv")
                    }
                }

                Spacer(minLength: 16)

                Text("MI · RC003")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(Color.white.opacity(0.24))
                    .padding(.bottom, 16)
            }
        }
        .frame(width: 182, height: 512)
    }

    private var dpadRing: some View {
        ZStack {
            Circle()
                .fill(Color(white: 0.11))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1.2))

            dpadChip(.up, icon: "chevron.up").offset(y: -44)
            dpadChip(.down, icon: "chevron.down").offset(y: 44)
            dpadChip(.left, icon: "chevron.left").offset(x: -44)
            dpadChip(.right, icon: "chevron.right").offset(x: 44)

            roundKey(.ok, size: 54, icon: nil, textOverride: "OK")
        }
    }

    private var volumeRocker: some View {
        VStack(spacing: 1) {
            rockerHalf(.volUp, icon: "plus", topRounded: true)
            rockerHalf(.volDown, icon: "minus", topRounded: false)
        }
        .frame(width: 44, height: 102)
        .background(Capsule().fill(Color(white: 0.09)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
    }

    private func rockerHalf(_ key: KeyID, icon: String, topRounded: Bool) -> some View {
        let style = buttonVisual(for: key)
        return ZStack {
            UnevenRoundedRectangle(
                topLeadingRadius: topRounded ? 22 : 2,
                bottomLeadingRadius: topRounded ? 2 : 22,
                bottomTrailingRadius: topRounded ? 2 : 22,
                topTrailingRadius: topRounded ? 22 : 2
            )
            .fill(style.fill)
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: topRounded ? 22 : 2,
                    bottomLeadingRadius: topRounded ? 2 : 22,
                    bottomTrailingRadius: topRounded ? 2 : 22,
                    topTrailingRadius: topRounded ? 22 : 2
                )
                .strokeBorder(style.stroke, lineWidth: style.strokeWidth)
            )
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(style.fg)
        }
        .frame(width: 42, height: 50)
    }

    private func dpadChip(_ key: KeyID, icon: String) -> some View {
        let style = buttonVisual(for: key)
        return ZStack {
            Circle()
                .fill(style.fill)
                .overlay(Circle().strokeBorder(style.stroke, lineWidth: style.strokeWidth))
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(style.fg)
        }
        .frame(width: 34, height: 34)
    }

    private func roundKey(_ key: KeyID, size: CGFloat, icon: String?, textOverride: String? = nil) -> some View {
        let style = buttonVisual(for: key)
        return ZStack {
            Circle()
                .fill(style.fill)
                .overlay(Circle().strokeBorder(style.stroke, lineWidth: style.strokeWidth))
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: size * 0.34, weight: .semibold))
                    .foregroundStyle(style.fg)
            } else if let textOverride {
                Text(textOverride)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(style.fg)
            }
        }
        .frame(width: size, height: size)
    }

    private func buttonVisual(for key: KeyID) -> (fill: Color, stroke: Color, strokeWidth: CGFloat, fg: Color) {
        let isPressed = hud.pressedKey == key
        let isBound = hud.keySummaries[key] != nil

        if isPressed {
            return (accent, Color.white, 1.8, .black)
        }
        if isBound {
            return (Color(white: 0.14), accent.opacity(0.60), 1.2, .white)
        }
        return (Color(white: 0.10), Color.white.opacity(0.14), 0.9, Color.white.opacity(0.45))
    }
}

extension Color {
    init?(hex: String?) {
        guard let hex else { return nil }
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
