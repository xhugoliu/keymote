import KeymoteCore
import SwiftUI

/// Full-screen non-activating Overview (`总览`) overlay:
/// CrAnE-inspired dark monochrome drafting backdrop + true-proportion (`3.943 : 1`) RC003 silhouette
/// with 13 expanded 3-gesture cards (单击 / 双击 / 长按) linked by single-source Bézier leader lines,
/// covering both regular Layers (`层`) and built-in Tools (`工具`).
struct OverviewOverlayView: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Logical design canvas (uniformly scaled to any display resolution)
    private static let canvasWidth: CGFloat = 1160
    private static let canvasHeight: CGFloat = 700
    private static let cardWidth: CGFloat = 344
    private static let leftCardX: CGFloat = 24
    private static let rightCardX: CGFloat = 792

    // True-proportion RC003 placement (158 × 623, H/W = 3.943), single source for view & leader lines
    private static let remoteWidth: CGFloat = 158
    private static let remoteCenterY: CGFloat = canvasHeight / 2
    private static let cardHeight: CGFloat = 84
    private static let columnVerticalPad: CGFloat = 20
    private static let rightCardSpacing: CGFloat = KM.Space.md
    private static let columnSpan: CGFloat = CGFloat(rightKeys.count) * cardHeight + CGFloat(rightKeys.count - 1) * rightCardSpacing
    private static let leftCardSpacing: CGFloat = (columnSpan - CGFloat(leftKeys.count) * cardHeight) / CGFloat(leftKeys.count - 1)

    private static let leftKeys: [KeyID] = [.power, .up, .left, .back, .home, .menu]
    private static let rightKeys: [KeyID] = [.voice, .right, .ok, .down, .volUp, .volDown, .tv]

    private var remoteBodyRect: CGRect {
        let size = RC003Geometry.bodySize(width: Self.remoteWidth)
        return CGRect(
            x: (Self.canvasWidth - size.width) / 2,
            y: Self.remoteCenterY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    var body: some View {
        let hud = viewModel.snapshot.hud

        ZStack {
            // 1. Clean flat dark scrim (no vignette smudge)
            KM.Overlay.scrimOverview
                .ignoresSafeArea()

            // 2. Responsive scaled stage (equal 24pt screen-edge chrome margins top & bottom)
            GeometryReader { geo in
                let padX: CGFloat = KM.Layout.screenEdge
                let padY: CGFloat = KM.Layout.screenEdge
                let chromeHeightBudget: CGFloat = 36 + 30 + KM.Space.sm * 4
                let availW = max(320, geo.size.width - padX * 2)
                let availH = max(240, geo.size.height - padY * 2 - chromeHeightBudget)
                let scale = min(availW / Self.canvasWidth, availH / Self.canvasHeight, 1.08)

                VStack(spacing: KM.Space.sm) {
                    topBar(hud: hud)

                    Spacer(minLength: 0)

                    diagramStage(hud: hud)
                        .frame(width: Self.canvasWidth, height: Self.canvasHeight)
                        .scaleEffect(scale)
                        .frame(width: Self.canvasWidth * scale, height: Self.canvasHeight * scale)

                    Spacer(minLength: 0)

                    footerBar(hud: hud)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, padX)
                .padding(.vertical, padY)
            }
        }
        .animation(KM.Motion.easeOut(KM.Motion.snappy, reduceMotion: reduceMotion), value: hud.overviewTarget)
        .animation(KM.Motion.easeOut(KM.Motion.instant, reduceMotion: reduceMotion), value: hud.pressedKey)
    }

    // MARK: - Top & Footer Chrome (Single Centered Control Bar, Zero Redundant Badges)

    private func topBar(hud: HUDSnapshot) -> some View {
        let cycleLayers = hud.availableLayers.filter(\.isCycleLayer)
        let onDemandLayers = hud.availableLayers.filter { !$0.isCycleLayer }
        let compactTabs = (hud.availableLayers.count + hud.availableTools.count) > 6

        let content = HStack(spacing: KM.Space.xxs) {
            ForEach(cycleLayers) { layer in
                layerTabChip(layer: layer, hud: hud, compact: compactTabs)
            }

            if !onDemandLayers.isEmpty {
                Rectangle()
                    .fill(KM.Overlay.lineDefault)
                    .frame(width: KM.Stroke.regular, height: 14)
                    .padding(.horizontal, KM.Space.xxs)

                ForEach(onDemandLayers) { layer in
                    layerTabChip(layer: layer, hud: hud, compact: compactTabs)
                }
            }

            if !hud.availableTools.isEmpty {
                Rectangle()
                    .fill(KM.Overlay.lineDefault)
                    .frame(width: KM.Stroke.regular, height: 14)
                    .padding(.horizontal, KM.Space.xxs)

                ForEach(hud.availableTools) { tool in
                    let isSelected = hud.overviewTarget == .tool(tool.id)

                    HStack(spacing: KM.Space.xxs) {
                        Image(systemName: tool.symbolName)
                            .font(.system(size: compactTabs ? 10 : 10.5, weight: .medium))
                            .foregroundStyle(isSelected ? KM.Overlay.emphasisInk : KM.Overlay.inkSecondary)
                        Text(tool.name)
                            .font(compactTabs ? KM.TypeScale.label(isSelected ? .semibold : .regular) : KM.TypeScale.body(isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? KM.Overlay.emphasisInk : KM.Overlay.inkSecondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, compactTabs ? KM.Space.sm : KM.Space.md)
                    .padding(.vertical, KM.Space.xs)
                    .background(
                        RoundedRectangle(cornerRadius: KM.Layout.tabBarInnerRadius, style: .continuous)
                            .fill(isSelected ? KM.Overlay.emphasisFill : Color.clear)
                    )
                }
            }
        }
        .padding(KM.Layout.tabBarInset)
        .background(
            RoundedRectangle(cornerRadius: KM.Layout.tabBarOuterRadius, style: .continuous)
                .fill(KM.Overlay.surfaceBase)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Layout.tabBarOuterRadius, style: .continuous)
                        .strokeBorder(KM.Overlay.lineDefault, lineWidth: KM.Stroke.regular)
                )
        )

        return ViewThatFits(in: .horizontal) {
            content
            ScrollView(.horizontal, showsIndicators: false) {
                content
            }
        }
    }

    @ViewBuilder
    private func layerTabChip(layer: HUDLayerItem, hud: HUDSnapshot, compact: Bool) -> some View {
        let isSelected = hud.overviewTarget == .layer(layer.id)
        let isActiveUnderlying = layer.id == hud.activeLayerID

        HStack(spacing: KM.Space.xxs) {
            if isActiveUnderlying && !isSelected {
                Circle()
                    .fill(KM.Overlay.inkSecondary)
                    .frame(width: 4, height: 4)
            }
            Image(systemName: layer.icon)
                .font(.system(size: compact ? 10 : 10.5, weight: .medium))
                .foregroundStyle(isSelected ? KM.Overlay.emphasisInk : KM.Overlay.inkSecondary)
            Text(layer.name)
                .font(compact ? KM.TypeScale.label(isSelected ? .semibold : .regular) : KM.TypeScale.body(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? KM.Overlay.emphasisInk : KM.Overlay.inkSecondary)
                .lineLimit(1)

            if isActiveUnderlying, let sourceBadge = hud.source.badgeText {
                Text(sourceBadge)
                    .font(KM.TypeScale.micro(.medium, mono: true))
                    .foregroundStyle(isSelected ? KM.Overlay.emphasisInk.opacity(0.65) : KM.Overlay.inkMuted)
            } else if let roleBadge = layer.roleBadge {
                Text(roleBadge)
                    .font(KM.TypeScale.micro(.medium, mono: true))
                    .foregroundStyle(isSelected ? KM.Overlay.emphasisInk.opacity(0.65) : KM.Overlay.inkMuted)
            }
        }
        .padding(.horizontal, compact ? KM.Space.sm : KM.Space.md)
        .padding(.vertical, KM.Space.xs)
        .background(
            RoundedRectangle(cornerRadius: KM.Layout.tabBarInnerRadius, style: .continuous)
                .fill(isSelected ? KM.Overlay.emphasisFill : Color.clear)
        )
    }

    private func footerBar(hud: HUDSnapshot) -> some View {
        Group {
            if hud.isOverviewInteractive {
                HStack(spacing: KM.Space.sm) {
                    RC003LegendSegment(
                        alternatives: [[.left, .right], [.volUp, .volDown]],
                        label: L10n.tr("overview.footer.switch"),
                        iconSize: 13,
                        font: KM.TypeScale.label(.regular)
                    )
                    RC003LegendDot()
                    RC003LegendSegment(
                        [.up, .down],
                        label: L10n.tr("overview.footer.group"),
                        iconSize: 13,
                        font: KM.TypeScale.label(.regular)
                    )

                    switch hud.overviewTarget {
                    case .tool:
                        RC003LegendDot()
                        RC003LegendSegment(
                            [.ok],
                            label: L10n.tr("overview.footer.launchTool", hud.overviewTitle),
                            iconSize: 13,
                            font: KM.TypeScale.label(.regular)
                        )
                    case .layer(let targetID) where targetID != hud.activeLayerID:
                        RC003LegendDot()
                        RC003LegendSegment(
                            [.ok],
                            label: L10n.tr("overview.footer.switchLayer", hud.overviewTitle),
                            iconSize: 13,
                            font: KM.TypeScale.label(.regular)
                        )
                    case .layer:
                        EmptyView()
                    }

                    RC003LegendDot()
                    RC003LegendSegment(
                        [.menu],
                        label: L10n.tr("overview.footer.editSettings"),
                        iconSize: 13,
                        font: KM.TypeScale.label(.regular)
                    )

                    RC003LegendDot()
                    RC003LegendSegment(
                        alternatives: [[.back], [.power]],
                        label: L10n.tr("overview.footer.close"),
                        iconSize: 13,
                        font: KM.TypeScale.label(.regular)
                    )
                }
            } else if case .transient = hud.source {
                Text(L10n.tr("overview.footer.transientHint"))
                    .font(KM.TypeScale.label(.regular))
                    .foregroundStyle(KM.Overlay.inkSecondary)
            } else {
                HStack(spacing: KM.Space.xxs) {
                    Text(L10n.tr("overview.footer.holdPrefix"))
                        .font(KM.TypeScale.label(.regular))
                        .foregroundStyle(KM.Overlay.inkSecondary)
                    RC003KeyIcon(key: .power, size: 13)
                        .foregroundStyle(KM.Overlay.inkPrimary)
                    Text(L10n.tr("overview.footer.holdSuffix"))
                        .font(KM.TypeScale.label(.regular))
                        .foregroundStyle(KM.Overlay.inkSecondary)
                }
            }
        }
        .padding(.horizontal, KM.Layout.chromeBarPadX)
        .padding(.vertical, KM.Layout.chromeBarPadY)
        .background(
            RoundedRectangle(cornerRadius: KM.Layout.chromeBarRadius, style: .continuous)
                .fill(KM.Overlay.surfaceBase)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Layout.chromeBarRadius, style: .continuous)
                        .strokeBorder(KM.Overlay.lineDefault, lineWidth: KM.Stroke.regular)
                )
        )
    }

    // MARK: - Main Stage: Single-Source Bézier Connectors + True-Proportion RC003 + 13 Cards

    private func diagramStage(hud: HUDSnapshot) -> some View {
        let bodyRect = remoteBodyRect

        return ZStack(alignment: .topLeading) {
            // Layer 1: True-proportion (3.943 : 1) brushed-silver RC003 body
            RC003RemoteView(width: Self.remoteWidth, hud: hud)
                .position(x: bodyRect.midX, y: bodyRect.midY)

            // Layer 2: Single-source Bézier leader lines drawn above the remote rim (clean pin dots on keys)
            Canvas { context, _ in
                for (idx, key) in Self.leftKeys.enumerated() {
                    let from = RC003Geometry.stageAnchor(for: key, in: bodyRect)
                    let to = CGPoint(x: Self.leftCardX + Self.cardWidth, y: leftCardCenterY(index: idx))
                    drawLeaderLine(
                        in: &context,
                        from: from,
                        to: to,
                        isPressed: hud.pressedKey == key,
                        isBound: hud.keySummaries[key] != nil
                    )
                }
                for (idx, key) in Self.rightKeys.enumerated() {
                    let from = RC003Geometry.stageAnchor(for: key, in: bodyRect)
                    let to = CGPoint(x: Self.rightCardX, y: rightCardCenterY(index: idx))
                    drawLeaderLine(
                        in: &context,
                        from: from,
                        to: to,
                        isPressed: hud.pressedKey == key,
                        isBound: hud.keySummaries[key] != nil
                    )
                }
            }
            .frame(width: Self.canvasWidth, height: Self.canvasHeight)

            // Layer 3: Left 6 expanded gesture cards (uniform height, flush top/bottom with right column)
            ForEach(Array(Self.leftKeys.enumerated()), id: \.element) { idx, key in
                ExpandedKeyGestureCard(
                    key: key,
                    summary: hud.keySummaries[key],
                    isPressed: hud.pressedKey == key
                )
                .frame(width: Self.cardWidth, height: Self.cardHeight)
                .position(x: Self.leftCardX + Self.cardWidth / 2, y: leftCardCenterY(index: idx))
            }

            // Layer 4: Right 7 expanded gesture cards
            ForEach(Array(Self.rightKeys.enumerated()), id: \.element) { idx, key in
                ExpandedKeyGestureCard(
                    key: key,
                    summary: hud.keySummaries[key],
                    isPressed: hud.pressedKey == key
                )
                .frame(width: Self.cardWidth, height: Self.cardHeight)
                .position(x: Self.rightCardX + Self.cardWidth / 2, y: rightCardCenterY(index: idx))
            }
        }
    }

    private func leftCardCenterY(index: Int) -> CGFloat {
        // 6 cards, height 84, evenly distributed across the exact 660pt column span (top 20, bottom 20)
        Self.columnVerticalPad + CGFloat(index) * (Self.cardHeight + Self.leftCardSpacing) + Self.cardHeight / 2
    }

    private func rightCardCenterY(index: Int) -> CGFloat {
        // 7 cards, height 84, spacing 12 -> total 660pt column span (top 20, bottom 20)
        Self.columnVerticalPad + CGFloat(index) * (Self.cardHeight + Self.rightCardSpacing) + Self.cardHeight / 2
    }

    private func drawLeaderLine(
        in context: inout GraphicsContext,
        from: CGPoint,
        to: CGPoint,
        isPressed: Bool,
        isBound: Bool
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
            KM.Overlay.leaderPressed
        } else if isBound {
            KM.Overlay.leaderBound
        } else {
            KM.Overlay.leaderEmpty
        }

        let lineWidth: CGFloat = if isPressed {
            KM.Stroke.emphasis
        } else if isBound {
            KM.Stroke.regular
        } else {
            KM.Stroke.hairline
        }

        // Subtle dark halo behind active/bound strokes so lines remain crisp crossing the silver aluminum rim
        if isPressed || isBound {
            context.stroke(
                path,
                with: .color(KM.Overlay.glyphHalo.opacity(isPressed ? 0.55 : 0.30)),
                style: StrokeStyle(lineWidth: lineWidth + 1.5, lineCap: .round)
            )
        }

        context.stroke(
            path,
            with: .color(strokeColor),
            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
        )

        // Technical pin dots at button rim & card edge
        let dotR: CGFloat = isPressed ? 3.2 : 2.1
        let haloR: CGFloat = dotR + 1.0
        let startHalo = Path(ellipseIn: CGRect(x: from.x - haloR, y: from.y - haloR, width: haloR * 2, height: haloR * 2))
        let startDot = Path(ellipseIn: CGRect(x: from.x - dotR, y: from.y - dotR, width: dotR * 2, height: dotR * 2))
        let endDot = Path(ellipseIn: CGRect(x: to.x - dotR, y: to.y - dotR, width: dotR * 2, height: dotR * 2))
        context.fill(startHalo, with: .color(KM.Overlay.glyphHalo.opacity(0.65)))
        context.fill(startDot, with: .color(strokeColor))
        context.fill(endDot, with: .color(strokeColor))
    }
}

// MARK: - Expanded 3-Gesture Card (Monochrome Architectural Clarity)

private struct ExpandedKeyGestureCard: View {
    let key: KeyID
    let summary: HUDKeySlotSummary?
    let isPressed: Bool

    private var descriptor: RC003KeyDescriptor? {
        RC003HardwareSpec.descriptorByKey[key]
    }

    private var isBound: Bool {
        summary != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KM.Space.xs) {
            // Card header: canonical SVG key icon + key name
            HStack(spacing: KM.Space.xs) {
                RC003KeyIcon(key: key, size: 14)
                    .foregroundStyle(isPressed || isBound ? KM.Overlay.inkPrimary : KM.Overlay.inkMuted)

                Text(fullKeyName)
                    .font(KM.TypeScale.body(.medium))
                    .foregroundStyle(isPressed || isBound ? KM.Overlay.inkPrimary : KM.Overlay.inkSecondary)
            }

            // 3 expanded gesture wells: Tap / Double-Tap / Hold with top-right ms badge
            HStack(spacing: KM.Space.xs) {
                gestureWell(title: L10n.tr("overview.slot.tap"), thresholdMs: nil, value: summary?.tapLabel)
                gestureWell(title: L10n.tr("overview.slot.doubleTap"), thresholdMs: summary?.doubleTapMs, value: summary?.doubleTapLabel)
                gestureWell(title: holdColumnTitle, thresholdMs: summary?.holdMs, value: summary?.holdLabel)
            }
        }
        .padding(KM.Layout.cardInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: KM.Layout.cardOuterRadius, style: .continuous)
                .fill(isPressed ? KM.Overlay.surfaceHover : (isBound ? KM.Overlay.surfaceCard : KM.Overlay.surfaceMuted))
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Layout.cardOuterRadius, style: .continuous)
                        .strokeBorder(
                            isPressed ? KM.Overlay.lineFocus : (isBound ? KM.Overlay.lineDefault : KM.Overlay.lineSubtle),
                            lineWidth: isPressed ? KM.Stroke.emphasis : (isBound ? KM.Stroke.regular : KM.Stroke.hairline)
                        )
                )
        )
    }

    private func gestureWell(title: String, thresholdMs: Int?, value: String?) -> some View {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hasValue = !trimmed.isEmpty

        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: KM.Space.xxxs) {
                Text(title)
                    .font(KM.TypeScale.micro(.medium))
                    .foregroundStyle(hasValue ? KM.Overlay.inkSecondary : KM.Overlay.inkMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: KM.Space.xxxs)

                if hasValue, let thresholdMs, thresholdMs > 0 {
                    Text("\(thresholdMs)ms")
                        .font(KM.TypeScale.micro(.regular, mono: true))
                        .foregroundStyle(KM.Overlay.inkMuted)
                        .lineLimit(1)
                        .fixedSize()
                }
            }

            Spacer(minLength: 0)

            if hasValue {
                Text(trimmed)
                    .font(KM.TypeScale.label(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(KM.Overlay.inkPrimary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, KM.Space.xs)
        .padding(.vertical, KM.Space.xxs)
        .background(
            RoundedRectangle(cornerRadius: KM.Layout.cardInnerRadius, style: .continuous)
                .fill(hasValue ? KM.Overlay.surfaceWellActive : KM.Overlay.surfaceWell)
                .overlay(
                    RoundedRectangle(cornerRadius: KM.Layout.cardInnerRadius, style: .continuous)
                        .strokeBorder(
                            hasValue ? KM.Overlay.lineDefault : KM.Overlay.lineSubtle,
                            lineWidth: KM.Stroke.hairline
                        )
                )
        )
    }

    private var holdColumnTitle: String {
        switch summary?.holdMode {
        case .continuous: return L10n.tr("overview.slot.holdContinuous")
        case .repeat: return L10n.tr("overview.slot.holdRepeat")
        case .trigger, nil: return L10n.tr("overview.slot.hold")
        }
    }

    private var fullKeyName: String {
        key.localizedFullName
    }
}
