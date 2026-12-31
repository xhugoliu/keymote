import KeymoteCore
import SwiftUI

/// Single source of truth for the physical geometry of the Xiaomi Bluetooth Remote 2 Pro (`RC003`).
///
/// All coordinates are normalized to body width `W = 1.0` from verified hardware specs
/// (`138 × 35 × 8.9 mm`, aspect ratio `H/W = 3.9429`) and direct pixel measurements of
/// official front product photography (`260 × 1025 px`, `H/W = 3.9423`).
///
/// Both `RC003RemoteView` rendering and `OverviewOverlayView` Bézier leader-line anchors
/// derive exclusively from this specification so visuals and anchors can never drift.
enum RC003Geometry {
    /// Physical length / width (`138 mm / 35 mm`).
    static let aspectRatio: CGFloat = 138.0 / 35.0 // 3.942857...

    /// Subtle machined outer corner chamfer (~1.2 mm on 35 mm width).
    static let cornerRadiusRatio: CGFloat = 0.036

    // Top row silver metallic buttons (Power / Voice)
    static let topButtonDiameter: CGFloat = 0.225
    static let topButtonY: CGFloat = 0.269
    static let powerX: CGFloat = 0.242
    static let voiceX: CGFloat = 0.758

    // 5-way seamless black D-pad ring + flush recessed center OK circle
    static let dpadCenterY: CGFloat = 0.890
    static let dpadOuterDiameter: CGFloat = 0.830
    static let okDiameter: CGFloat = 0.436
    static let dpadDotOrbitRadius: CGFloat = 0.365
    static let dpadDotDiameter: CGFloat = 0.020
    static let dpadSectorAnchorRadius: CGFloat = 0.316

    // Lower 3×2 matte black cluster (Back / Home / Menu + Volume Rocker + TV)
    static let lowerButtonDiameter: CGFloat = 0.331
    static let leftColumnX: CGFloat = 0.292
    static let rightColumnX: CGFloat = 0.708
    static let backY: CGFloat = 1.510
    static let homeY: CGFloat = 1.886
    static let menuY: CGFloat = 2.262

    // Seamless vertical volume pill (aligned flush from Back top to Home bottom)
    static let volumeCenterY: CGFloat = (backY + homeY) / 2.0 // 1.698
    static let volumeHeight: CGFloat = (homeY - backY) + lowerButtonDiameter // 0.707

    // Lower grip palm zone markings (61.5% – 100% open aluminum surface)
    static let nfcCenterY: CGFloat = 2.946
    static let brandCenterY: CGFloat = 3.621

    /// Computes exact remote body height for a given rendered width `w`.
    static func bodySize(width: CGFloat) -> CGSize {
        CGSize(width: width, height: (width * aspectRatio).rounded())
    }

    /// Normalized center `(x, y)` in `W = 1.0` units for any RC003 physical key.
    static func normalizedAnchor(for key: KeyID) -> CGPoint {
        switch key {
        case .power:   return CGPoint(x: powerX, y: topButtonY)
        case .voice:   return CGPoint(x: voiceX, y: topButtonY)
        case .up:      return CGPoint(x: 0.500, y: dpadCenterY - dpadSectorAnchorRadius)
        case .down:    return CGPoint(x: 0.500, y: dpadCenterY + dpadSectorAnchorRadius)
        case .left:    return CGPoint(x: 0.500 - dpadSectorAnchorRadius, y: dpadCenterY)
        case .right:   return CGPoint(x: 0.500 + dpadSectorAnchorRadius, y: dpadCenterY)
        case .ok:      return CGPoint(x: 0.500, y: dpadCenterY)
        case .back:    return CGPoint(x: leftColumnX, y: backY)
        case .home:    return CGPoint(x: leftColumnX, y: homeY)
        case .menu:    return CGPoint(x: leftColumnX, y: menuY)
        case .volUp:   return CGPoint(x: rightColumnX, y: backY)
        case .volDown: return CGPoint(x: rightColumnX, y: homeY)
        case .tv:      return CGPoint(x: rightColumnX, y: menuY)
        default:       return CGPoint(x: 0.500, y: aspectRatio / 2.0)
        }
    }

    /// Leader-line attachment point in `W = 1.0` units: pins cleanly onto the outer rim of
    /// icon-bearing round buttons, exact centers of the 4 D-pad tactile micro-dots, and exact OK center.
    static func normalizedLeaderAnchor(for key: KeyID) -> CGPoint {
        let topR = topButtonDiameter / 2.0
        let lowerR = lowerButtonDiameter / 2.0
        switch key {
        case .power:   return CGPoint(x: powerX - topR * 0.92, y: topButtonY)
        case .voice:   return CGPoint(x: voiceX + topR * 0.92, y: topButtonY)
        case .up:      return CGPoint(x: 0.500, y: dpadCenterY - dpadDotOrbitRadius)
        case .down:    return CGPoint(x: 0.500, y: dpadCenterY + dpadDotOrbitRadius)
        case .left:    return CGPoint(x: 0.500 - dpadDotOrbitRadius, y: dpadCenterY)
        case .right:   return CGPoint(x: 0.500 + dpadDotOrbitRadius, y: dpadCenterY)
        case .ok:      return CGPoint(x: 0.500, y: dpadCenterY)
        case .back:    return CGPoint(x: leftColumnX - lowerR * 0.92, y: backY)
        case .home:    return CGPoint(x: leftColumnX - lowerR * 0.92, y: homeY)
        case .menu:    return CGPoint(x: leftColumnX - lowerR * 0.92, y: menuY)
        case .volUp:   return CGPoint(x: rightColumnX + lowerR * 0.92, y: backY)
        case .volDown: return CGPoint(x: rightColumnX + lowerR * 0.92, y: homeY)
        case .tv:      return CGPoint(x: rightColumnX + lowerR * 0.92, y: menuY)
        default:       return normalizedAnchor(for: key)
        }
    }

    /// Converts a key's leader attachment anchor into parent stage coordinates given the remote body's frame.
    static func stageAnchor(for key: KeyID, in bodyRect: CGRect) -> CGPoint {
        let norm = normalizedLeaderAnchor(for: key)
        return CGPoint(
            x: bodyRect.minX + norm.x * bodyRect.width,
            y: bodyRect.minY + norm.y * bodyRect.width
        )
    }
}

// MARK: - 3B Restrained Brushed-Metallic RC003 Illustration View

enum RC003SurfaceStyle: Equatable, Sendable {
    /// Full-screen dark HUD overlay (`OverviewOverlayView`) with deeper ambient shadow.
    case darkOverlay
    /// Adaptive light/dark Settings window paper/graphite canvas (no dark backdrop box required).
    case adaptiveSurface
}

/// True-proportion (`3.943 : 1`) RC003 remote body with restrained satin-silver aluminum finish,
/// matching silver top keys, seamless charcoal 5-way D-pad ring with tactile cardinal micro-dots,
/// tight lower 3×2 cluster, seamless volume pill, and open lower NFC / grip expanse.
struct RC003RemoteView: View {
    @Environment(\.colorScheme) private var colorScheme

    let width: CGFloat
    let pressedKey: KeyID?
    let boundKeys: Set<KeyID>
    let selectedKey: KeyID?
    let surfaceStyle: RC003SurfaceStyle
    let onSelectKey: ((KeyID) -> Void)?

    init(
        width: CGFloat,
        pressedKey: KeyID? = nil,
        boundKeys: Set<KeyID> = [],
        selectedKey: KeyID? = nil,
        surfaceStyle: RC003SurfaceStyle = .darkOverlay,
        onSelectKey: ((KeyID) -> Void)? = nil
    ) {
        self.width = width
        self.pressedKey = pressedKey
        self.boundKeys = boundKeys
        self.selectedKey = selectedKey
        self.surfaceStyle = surfaceStyle
        self.onSelectKey = onSelectKey
    }

    init(width: CGFloat, hud: HUDSnapshot) {
        self.width = width
        self.pressedKey = hud.pressedKey
        self.boundKeys = Set(hud.keySummaries.keys)
        self.selectedKey = nil
        self.surfaceStyle = .darkOverlay
        self.onSelectKey = nil
    }

    private var bodySize: CGSize { RC003Geometry.bodySize(width: width) }
    private var w: CGFloat { bodySize.width }
    private var h: CGFloat { bodySize.height }

    // Restrained studio satin-silver palette (harmonizes with CrAnE dark monochrome scrim)
    private static let shellHorizontalSheen = LinearGradient(
        stops: [
            .init(color: Color(white: 0.44), location: 0.00),
            .init(color: Color(white: 0.72), location: 0.03),
            .init(color: Color(white: 0.80), location: 0.07),
            .init(color: Color(white: 0.72), location: 0.22),
            .init(color: Color(white: 0.65), location: 0.52),
            .init(color: Color(white: 0.59), location: 0.80),
            .init(color: Color(white: 0.44), location: 0.94),
            .init(color: Color(white: 0.62), location: 0.98),
            .init(color: Color(white: 0.39), location: 1.00),
        ],
        startPoint: .leading,
        endPoint: .trailing
    )

    private static let shellVerticalGlaze = LinearGradient(
        stops: [
            .init(color: Color.white.opacity(0.14), location: 0.00),
            .init(color: Color.white.opacity(0.00), location: 0.36),
            .init(color: Color.white.opacity(0.06), location: 0.72),
            .init(color: Color.black.opacity(0.10), location: 1.00),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    private static let darkCapGradient = LinearGradient(
        colors: [Color(white: 0.145), Color(white: 0.215)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    private static let darkRimGradient = LinearGradient(
        colors: [Color.white.opacity(0.32), Color.white.opacity(0.07), Color.white.opacity(0.20)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    var body: some View {
        let cornerR = w * RC003Geometry.cornerRadiusRatio
        let shellShape = RoundedRectangle(cornerRadius: cornerR, style: .continuous)

        ZStack(alignment: .topLeading) {
            // 1. Machined brushed-aluminum shell
            shellShape
                .fill(Self.shellHorizontalSheen)
                .overlay(shellShape.fill(Self.shellVerticalGlaze))
                .overlay(
                    // Subtle brushed horizontal grain texture
                    Canvas { ctx, size in
                        let step: CGFloat = 2.0
                        var y: CGFloat = 1
                        while y < size.height {
                            var line = Path()
                            line.move(to: CGPoint(x: 0, y: y))
                            line.addLine(to: CGPoint(x: size.width, y: y))
                            ctx.stroke(line, with: .color(Color.white.opacity(0.025)), lineWidth: 0.5)
                            y += step
                        }
                    }
                    .clipShape(shellShape)
                )
                .overlay(
                    shellShape
                        .strokeBorder(
                            LinearGradient(
                                colors: isLightPaperSurface
                                    ? [Color.black.opacity(0.14), Color.black.opacity(0.32)]
                                    : [Color.white.opacity(0.45), Color.black.opacity(0.35)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: KM.Stroke.regular
                        )
                )
                .shadow(
                    color: isLightPaperSurface ? KM.Shadow.remotePaperColor : KM.Shadow.remoteColor,
                    radius: isLightPaperSurface ? KM.Shadow.remotePaperRadius : KM.Shadow.remoteRadius,
                    y: isLightPaperSurface ? KM.Shadow.remotePaperY : KM.Shadow.remoteY
                )

            // 2. Top silver buttons (Power / Voice) — rendered from canonical SVG icons
            silverRoundKey(.power)
                .position(point(x: RC003Geometry.powerX, y: RC003Geometry.topButtonY))

            silverRoundKey(.voice)
                .position(point(x: RC003Geometry.voiceX, y: RC003Geometry.topButtonY))

            // 3. Seamless 5-way matte-black D-pad ring + recessed OK
            dpadAssembly
                .position(point(x: 0.500, y: RC003Geometry.dpadCenterY))

            // 4. Lower 3×2 matte-black cluster — rendered from canonical SVG icons
            darkRoundKey(.back, iconScale: 0.42)
                .position(point(x: RC003Geometry.leftColumnX, y: RC003Geometry.backY))

            darkRoundKey(.home, iconScale: 0.42)
                .position(point(x: RC003Geometry.leftColumnX, y: RC003Geometry.homeY))

            darkRoundKey(.menu, iconScale: 0.42)
                .position(point(x: RC003Geometry.leftColumnX, y: RC003Geometry.menuY))

            volumeRocker
                .position(point(x: RC003Geometry.rightColumnX, y: RC003Geometry.volumeCenterY))

            darkRoundKey(.tv, iconScale: 0.50)
                .position(point(x: RC003Geometry.rightColumnX, y: RC003Geometry.menuY))

            // 5. Lower grip expanse: subtle etched NFC emblem + RC003 wordmark
            RC003NFCGlyph(size: w * 0.088)
                .foregroundStyle(Color(white: 0.22).opacity(0.68))
                .position(point(x: 0.500, y: RC003Geometry.nfcCenterY))

            Text("RC003")
                .font(.system(size: max(8, w * 0.064), weight: .semibold, design: .monospaced))
                .tracking(w * 0.018)
                .foregroundStyle(Color(white: 0.22).opacity(0.55))
                .position(point(x: 0.500, y: RC003Geometry.brandCenterY))
        }
        .frame(width: w, height: h)
    }

    // MARK: - Subcomponents

    private var isLightPaperSurface: Bool {
        surfaceStyle == .adaptiveSurface && colorScheme == .light
    }

    private func point(x: CGFloat, y: CGFloat) -> CGPoint {
        CGPoint(x: x * w, y: y * w)
    }

    private func isPressed(_ key: KeyID) -> Bool {
        pressedKey == key
    }

    private func isBound(_ key: KeyID) -> Bool {
        boundKeys.contains(key)
    }

    private func isSelected(_ key: KeyID) -> Bool {
        selectedKey == key
    }

    private func selectIfInteractive(_ key: KeyID) {
        onSelectKey?(key)
    }

    /// Top metallic silver button (Power / Voice) matching real RC003.
    /// Keeps authentic satin-silver material when selected (framed by crisp dark focus ring);
    /// inverts to dark ink only on physical key press.
    private func silverRoundKey(_ key: KeyID) -> some View {
        let d = w * RC003Geometry.topButtonDiameter
        let pressed = isPressed(key)
        let selected = isSelected(key)
        let bound = isBound(key)

        return ZStack {
            // Outer machined recess gap
            Circle()
                .fill(Color(white: 0.12))
                .frame(width: d + 1.8, height: d + 1.8)

            // Brushed silver keycap (inverts only when physically pressed)
            Circle()
                .fill(
                    pressed
                        ? AnyShapeStyle(KM.Overlay.emphasisInk)
                        : AnyShapeStyle(
                            LinearGradient(
                                colors: selected
                                    ? [Color(white: 0.94), Color(white: 0.80), Color(white: 0.72)]
                                    : [Color(white: 0.86), Color(white: 0.72), Color(white: 0.64)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .overlay(
                    Circle().strokeBorder(
                        pressed
                            ? KM.Overlay.emphasisFill
                            : (selected ? KM.Overlay.emphasisInk : Color.white.opacity(bound ? 0.65 : 0.35)),
                        lineWidth: selected ? KM.Stroke.emphasis : (pressed ? 1.25 : 0.85)
                    )
                )
                .frame(width: d, height: d)

            RC003KeyIcon(key: key, size: d * 0.56)
                .foregroundStyle(
                    pressed
                        ? KM.Overlay.emphasisFill
                        : Color(white: (bound || selected) ? 0.10 : 0.34)
                )

            if selected && !pressed {
                Circle()
                    .strokeBorder(KM.Overlay.emphasisInk.opacity(0.85), lineWidth: KM.Stroke.emphasis)
                    .frame(width: d + 7.0, height: d + 7.0)
            }
        }
        .contentShape(Circle())
        .onTapGesture { selectIfInteractive(key) }
    }

    /// Seamless anodized charcoal 5-way D-pad ring with distinct pressed (solid inversion) vs
    /// selected (preserves authentic matte-black finish with crisp focus ring & subtle lift),
    /// using the canonical RC003 SVG icons for all 4 directional sectors and center OK.
    private var dpadAssembly: some View {
        let outerD = w * RC003Geometry.dpadOuterDiameter
        let okD = w * RC003Geometry.okDiameter
        let outerR = outerD / 2
        let okR = okD / 2
        let iconOrbit = w * RC003Geometry.dpadSectorAnchorRadius
        let dirIconSize = max(9, w * 0.115)
        let okPressed = isPressed(.ok)
        let okSelected = isSelected(.ok)
        let okBound = isBound(.ok)

        return ZStack {
            // Machined outer bezel recess
            Circle()
                .fill(Color(white: 0.06))
                .frame(width: outerD + 2.5, height: outerD + 2.5)

            // Main seamless matte charcoal ring
            Circle()
                .fill(Self.darkCapGradient)
                .overlay(Circle().strokeBorder(Self.darkRimGradient, lineWidth: 1.0))
                .frame(width: outerD, height: outerD)

            // Interactive 90° annular sectors: pressed -> full inversion; selected -> restrained luminance lift + crisp arc
            ForEach(
                [
                    (KeyID.up, -135.0, -45.0),
                    (KeyID.right, -45.0, 45.0),
                    (KeyID.down, 45.0, 135.0),
                    (KeyID.left, 135.0, 225.0),
                ],
                id: \.0
            ) { dirKey, startDeg, endDeg in
                let pressed = isPressed(dirKey)
                let selected = isSelected(dirKey)
                let sector = AnnularSectorShape(
                    innerRadius: okR + 1.5,
                    outerRadius: outerR - 1.0,
                    startAngle: .degrees(startDeg),
                    endAngle: .degrees(endDeg)
                )
                sector
                    .fill(
                        pressed
                            ? KM.Overlay.emphasisFill
                            : (selected ? Color.white.opacity(0.18) : Color.clear)
                    )
                    .overlay(
                        sector.stroke(
                            selected && !pressed ? KM.Overlay.emphasisFill.opacity(0.88) : Color.clear,
                            lineWidth: KM.Stroke.emphasis
                        )
                    )
                    .frame(width: outerD, height: outerD)
                    .contentShape(sector)
                    .onTapGesture { selectIfInteractive(dirKey) }
            }

            // 4 cardinal solid-triangle SVG icons (`rc003-{up,down,left,right}.svg`) centered in each annular sector
            dpadDirectionIcon(.up, size: dirIconSize).offset(y: -iconOrbit).allowsHitTesting(false)
            dpadDirectionIcon(.down, size: dirIconSize).offset(y: iconOrbit).allowsHitTesting(false)
            dpadDirectionIcon(.left, size: dirIconSize).offset(x: -iconOrbit).allowsHitTesting(false)
            dpadDirectionIcon(.right, size: dirIconSize).offset(x: iconOrbit).allowsHitTesting(false)

            // Recessed center OK button seam
            Circle()
                .fill(Color(white: 0.05))
                .frame(width: okD + 2.0, height: okD + 2.0)

            // Flush matte-black center OK button (canonical `rc003-ok.svg`)
            Circle()
                .fill(
                    okPressed
                        ? AnyShapeStyle(KM.Overlay.emphasisFill)
                        : AnyShapeStyle(
                            LinearGradient(
                                colors: okSelected
                                    ? [Color(white: 0.24), Color(white: 0.30)]
                                    : [Color(white: 0.175), Color(white: 0.235)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .overlay(
                    Circle().strokeBorder(
                        okPressed
                            ? KM.Overlay.emphasisFill
                            : (okSelected ? KM.Overlay.emphasisFill.opacity(0.92) : (okBound ? Color.white.opacity(0.28) : Color.white.opacity(0.10))),
                        lineWidth: okSelected ? 1.75 : (okPressed ? 1.25 : 0.9)
                    )
                )
                .frame(width: okD, height: okD)
                .overlay(
                    RC003KeyIcon(key: .ok, size: max(10, okD * 0.28))
                        .foregroundStyle(
                            okPressed
                                ? KM.Overlay.emphasisInk
                                : (okSelected ? KM.Overlay.emphasisFill : Color.white.opacity(okBound ? 0.34 : 0.12))
                        )
                        .allowsHitTesting(false)
                )
                .contentShape(Circle())
                .onTapGesture { selectIfInteractive(.ok) }
        }
        .frame(width: outerD + 3, height: outerD + 3)
    }

    private func dpadDirectionIcon(_ key: KeyID, size: CGFloat) -> some View {
        let pressed = isPressed(key)
        let selected = isSelected(key)
        let bound = isBound(key)
        return RC003KeyIcon(key: key, size: size)
            .foregroundStyle(
                pressed
                    ? KM.Overlay.emphasisInk
                    : (selected ? KM.Overlay.emphasisFill : Color.white.opacity(bound ? 0.72 : 0.24))
            )
    }

    /// Matte-black circular button for Back, Home, Menu, and TV.
    /// Keeps charcoal keycap material on selection with a crisp white rim + outer ink focus ring.
    private func darkRoundKey(_ key: KeyID, iconScale: CGFloat) -> some View {
        let d = w * RC003Geometry.lowerButtonDiameter
        let pressed = isPressed(key)
        let selected = isSelected(key)
        let bound = isBound(key)

        return ZStack {
            Circle()
                .fill(Color(white: 0.06))
                .frame(width: d + 2.0, height: d + 2.0)

            Circle()
                .fill(
                    pressed
                        ? AnyShapeStyle(KM.Overlay.emphasisFill)
                        : AnyShapeStyle(
                            selected
                                ? LinearGradient(colors: [Color(white: 0.24), Color(white: 0.30)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                : Self.darkCapGradient
                        )
                )
                .overlay(
                    Circle().strokeBorder(
                        pressed
                            ? AnyShapeStyle(KM.Overlay.emphasisFill)
                            : (selected
                                ? AnyShapeStyle(KM.Overlay.emphasisFill.opacity(0.92))
                                : (bound ? AnyShapeStyle(Self.darkRimGradient) : AnyShapeStyle(Color.white.opacity(0.10)))),
                        lineWidth: selected ? 1.75 : (pressed ? 1.25 : 0.9)
                    )
                )
                .frame(width: d, height: d)

            RC003KeyIcon(key: key, size: d * iconScale)
                .foregroundStyle(
                    pressed
                        ? KM.Overlay.emphasisInk
                        : (selected ? KM.Overlay.emphasisFill : Color.white.opacity(bound ? 0.88 : 0.34))
                )

            if selected && !pressed {
                Circle()
                    .strokeBorder(KM.Overlay.emphasisInk.opacity(0.75), lineWidth: KM.Stroke.regular)
                    .frame(width: d + 5.5, height: d + 5.5)
            }
        }
        .contentShape(Circle())
        .onTapGesture { selectIfInteractive(key) }
    }

    /// Seamless capsule volume rocker with gentle upper/lower dish shading & distinct pressed vs selected feedback.
    private var volumeRocker: some View {
        let pillW = w * RC003Geometry.lowerButtonDiameter
        let pillH = w * RC003Geometry.volumeHeight
        let upPressed = isPressed(.volUp)
        let downPressed = isPressed(.volDown)
        let upSelected = isSelected(.volUp)
        let downSelected = isSelected(.volDown)
        let upBound = isBound(.volUp)
        let downBound = isBound(.volDown)
        let glyphOffset = (RC003Geometry.homeY - RC003Geometry.backY) * w / 2.0

        return ZStack {
            Capsule(style: .continuous)
                .fill(Color(white: 0.06))
                .frame(width: pillW + 2.0, height: pillH + 2.0)

            ZStack {
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.16), Color(white: 0.13), Color(white: 0.19)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // Subtle physical concave dish cues on upper/lower halves
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.06), Color.clear],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                    .frame(width: pillW, height: pillW)
                    .offset(y: -glyphOffset)

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.black.opacity(0.24), Color.white.opacity(0.04)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: pillW, height: pillW)
                    .offset(y: glyphOffset)

                // Pressed -> full half inversion; Selected -> subtle luminous charcoal lift + hairline divider
                VStack(spacing: 0) {
                    (upPressed ? KM.Overlay.emphasisFill : (upSelected ? Color.white.opacity(0.18) : Color.clear))
                        .contentShape(Rectangle())
                        .onTapGesture { selectIfInteractive(.volUp) }
                    (downPressed ? KM.Overlay.emphasisFill : (downSelected ? Color.white.opacity(0.18) : Color.clear))
                        .contentShape(Rectangle())
                        .onTapGesture { selectIfInteractive(.volDown) }
                }
            }
            .frame(width: pillW, height: pillH)
            .clipShape(Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        (upSelected || downSelected)
                            ? AnyShapeStyle(KM.Overlay.emphasisFill.opacity(0.90))
                            : AnyShapeStyle(Self.darkRimGradient),
                        lineWidth: (upSelected || downSelected) ? 1.75 : 0.9
                    )
            )

            // Crisp `+` and `−` canonical SVG silkscreen symbols aligned with Back & Home centers
            RC003KeyIcon(key: .volUp, size: pillW * 0.40)
                .foregroundStyle(
                    upPressed
                        ? KM.Overlay.emphasisInk
                        : (upSelected ? KM.Overlay.emphasisFill : Color.white.opacity(upBound ? 0.88 : 0.34))
                )
                .offset(y: -glyphOffset)
                .allowsHitTesting(false)

            RC003KeyIcon(key: .volDown, size: pillW * 0.40)
                .foregroundStyle(
                    downPressed
                        ? KM.Overlay.emphasisInk
                        : (downSelected ? KM.Overlay.emphasisFill : Color.white.opacity(downBound ? 0.88 : 0.34))
                )
                .offset(y: glyphOffset)
                .allowsHitTesting(false)
        }
        .frame(width: pillW + 2.0, height: pillH + 2.0)
    }
}

// MARK: - Geometric Shapes & Physical Silkscreen Glyphs

private struct AnnularSectorShape: Shape {
    let innerRadius: CGFloat
    let outerRadius: CGFloat
    let startAngle: Angle
    let endAngle: Angle

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.addArc(center: c, radius: outerRadius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        p.addArc(center: c, radius: innerRadius, startAngle: endAngle, endAngle: startAngle, clockwise: true)
        p.closeSubpath()
        return p
    }
}

/// Minimalist etched NFC emblem matching the physical RC003 lower-third mark.
private struct RC003NFCGlyph: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .strokeBorder(lineWidth: max(0.9, size * 0.10))
                .frame(width: size, height: size)
            Text("N")
                .font(.system(size: size * 0.62, weight: .bold, design: .default))
        }
    }
}
