import SwiftUI

/// Unified Keymote visual design tokens inspired by CrAnE / acex:
/// - **1A Achromatic CrAnE Monochrome**: black / gray / off-white luminance hierarchy and ink↔paper inversion,
///   reserving restrained micro-signals solely for modifier latch states (sticky / locked) and permission alerts.
/// - **2B Gentle macOS Minimalism**: cohesive `4 / 6 / 8 / 10 pt` continuous radii, crisp `0.75–1.5 pt` hairlines,
///   no nested capsules, no neon glows, and standard sans + monospace typography (zero `.rounded`).
/// - **4A Full-Surface Coverage**: unified dark HUD tokens for all 4 overlays + adaptive light/dark paper-and-ink
///   palette for the menu bar popover.
enum KM {

    // MARK: - Dark Monochrome Overlay Tokens (Overview, Layer Pill, Grid Pointer, Virtual Keyboard)

    enum Overlay {
        // Scrims (full-screen translucent masks)
        static let scrimOverview = Color.black.opacity(0.62)
        static let scrimGrid = Color.black.opacity(120.0 / 255.0) // Clickey-calibrated ~0.47 readability

        // Grayscale surfaces (inverted CrAnE E / C / A order on dark glass)
        static let surfaceBase = Color(white: 0.082).opacity(0.93)      // Primary floating panel / bar
        static let surfaceCard = Color(white: 0.114).opacity(0.88)      // Bound card / active surface
        static let surfaceMuted = Color(white: 0.082).opacity(0.56)     // Unbound card / quiet recess
        static let surfaceWell = Color.white.opacity(0.055)             // Empty slot / subtle control tile
        static let surfaceTile = Color.white.opacity(0.088)             // Standard neutral keycap tile
        static let surfaceWellActive = Color.white.opacity(0.118)       // Bound slot / elevated tile
        static let surfaceZoneAlt = Color.white.opacity(0.155)          // Secondary functional zone (no hue)
        static let surfaceHover = Color.white.opacity(0.18)             // Soft active / pressed wash

        // Ink↔Paper Inversion (CrAnE #EEE paper + acex #171717 ink)
        static let emphasisFill = Color(white: 0.933)                   // #EEEEEE — focused / selected fill
        static let emphasisPressed = Color(white: 0.78)                 // #C7C7C7 — tactile pressed dip
        static let emphasisInk = Color(white: 0.090)                    // #171717 — ink on emphasisFill

        // Borders & architectural hairlines (3 tiers)
        static let lineSubtle = Color.white.opacity(0.09)
        static let lineDefault = Color.white.opacity(0.18)
        static let lineStrong = Color.white.opacity(0.38)
        static let lineFocus = Color(white: 0.933)                      // #EEEEEE

        // Ink / text hierarchy (3 tiers)
        static let inkPrimary = Color(white: 0.933)                     // #EEEEEE (CrAnE E)
        static let inkSecondary = Color(white: 0.667)                   // #AAAAAA (CrAnE A)
        static let inkMuted = Color(white: 0.42)

        // Diagram, leader lines & quadtree grid
        static let leaderBound = Color.white.opacity(0.30)
        static let leaderEmpty = Color.white.opacity(0.11)
        static let leaderPressed = Color(white: 0.933)
        static let gridFine = Color.white.opacity(0.22)
        static let gridMid = Color.white.opacity(0.44)
        static let gridMajor = Color.white.opacity(0.86)
        static let gridDiagonal = Color.white.opacity(0.22)
        static let gridZoomTint = Color.white.opacity(0.035)
        static let glyphHalo = Color.black.opacity(0.58)

        // Restrained desaturated micro-signals (strictly limited to modifier latch & alerts)
        static let signalSticky = Color(red: 0.85, green: 0.68, blue: 0.42)   // Muted warm sand (#D9AD6B)
        static let signalLocked = Color(red: 0.56, green: 0.72, blue: 0.84)   // Muted slate ice (#8FB8D6)
        static let signalWarning = Color(red: 0.82, green: 0.58, blue: 0.36)  // Muted ochre (#D1945C)
    }

    // MARK: - Adaptive Menu Bar Popover Palette (CrAnE Light Paper / Dark Graphite)

    struct PopoverPalette: Sendable {
        let canvas: Color
        let surface: Color
        let surfaceRaised: Color
        let line: Color
        let lineStrong: Color
        let inkPrimary: Color
        let inkSecondary: Color
        let inkMuted: Color
        let activeFill: Color
        let activeInk: Color
        let warning: Color

        static let light = PopoverPalette(
            canvas: Color(white: 0.933),                                      // #EEEEEE (CrAnE E)
            surface: Color(white: 0.894),                                     // #E4E4E4
            surfaceRaised: Color(white: 0.961),                               // #F5F5F5
            line: Color(white: 0.800),                                        // #CCCCCC (CrAnE C)
            lineStrong: Color(white: 0.667),                                  // #AAAAAA (CrAnE A)
            inkPrimary: Color(white: 0.090),                                  // #171717 (acex ink)
            inkSecondary: Color(white: 0.400),                                // #666666 (CrAnE ink)
            inkMuted: Color(white: 0.533),                                    // #888888
            activeFill: Color(white: 0.090),                                  // #171717
            activeInk: Color(white: 0.933),                                   // #EEEEEE
            warning: Color(red: 0.70, green: 0.42, blue: 0.18)                // Editorial terracotta
        )

        static let dark = PopoverPalette(
            canvas: Color(white: 0.086),                                      // #161616
            surface: Color(white: 0.118),                                     // #1E1E1E
            surfaceRaised: Color(white: 0.148),                               // #262626
            line: Color(white: 0.185),                                        // #2F2F2F
            lineStrong: Color(white: 0.310),                                  // #4F4F4F
            inkPrimary: Color(white: 0.933),                                  // #EEEEEE
            inkSecondary: Color(white: 0.620),                                // #9E9E9E
            inkMuted: Color(white: 0.420),                                    // #6B6B6B
            activeFill: Color(white: 0.933),                                  // #EEEEEE
            activeInk: Color(white: 0.090),                                   // #171717
            warning: Overlay.signalWarning                                    // #D1945C
        )

        static func forScheme(_ scheme: ColorScheme) -> PopoverPalette {
            scheme == .dark ? .dark : .light
        }
    }

    // MARK: - Typography (6-Step Scale, Sans + Monospace, Zero `.rounded`)

    enum TypeScale {
        static func micro(_ weight: Font.Weight = .medium, mono: Bool = false) -> Font {
            .system(size: 9, weight: weight, design: mono ? .monospaced : .default)
        }

        static func caption(_ weight: Font.Weight = .regular, mono: Bool = false) -> Font {
            .system(size: 10, weight: weight, design: mono ? .monospaced : .default)
        }

        static func label(_ weight: Font.Weight = .medium, mono: Bool = false) -> Font {
            .system(size: 11, weight: weight, design: mono ? .monospaced : .default)
        }

        static func body(_ weight: Font.Weight = .medium, mono: Bool = false) -> Font {
            .system(size: 12, weight: weight, design: mono ? .monospaced : .default)
        }

        static func title(_ weight: Font.Weight = .semibold, mono: Bool = false) -> Font {
            .system(size: 14, weight: weight, design: mono ? .monospaced : .default)
        }

        static func keyGlyph(_ weight: Font.Weight = .medium, mono: Bool = true) -> Font {
            .system(size: 15, weight: weight, design: mono ? .monospaced : .default)
        }

        static func display(_ weight: Font.Weight = .semibold, mono: Bool = false) -> Font {
            .system(size: 22, weight: weight, design: mono ? .monospaced : .default)
        }
    }

    // MARK: - Geometry Metrics (4pt Module, 2B Gentle Radii, 3 Stroke Tiers)

    enum Space {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 6
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
    }

    enum Radius {
        static let xs: CGFloat = 4    // Inline badges, micro tags, segmented inner chips
        static let sm: CGFloat = 6    // Keycaps, gesture wells, buttons, tab items
        static let md: CGFloat = 8    // Cards, top/footer bars, layer pill, popover rows
        static let lg: CGFloat = 10   // Top-level floating panels (OSK, grid center toast)
    }

    enum Stroke {
        static let hairline: CGFloat = 0.75
        static let regular: CGFloat = 1.0
        static let emphasis: CGFloat = 1.5
    }

    enum Shadow {
        static let panelColor = Color.black.opacity(0.30)
        static let panelRadius: CGFloat = 12
        static let panelY: CGFloat = 4

        static let remoteColor = Color.black.opacity(0.48)
        static let remoteRadius: CGFloat = 18
        static let remoteY: CGFloat = 8
    }

    // MARK: - Motion (Reduce-Motion Aware)

    enum Motion {
        static let instant: Double = 0.08
        static let snappy: Double = 0.12
        static let gentle: Double = 0.18

        static func easeOut(_ duration: Double, reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : .easeOut(duration: duration)
        }
    }
}

// MARK: - Shared Hex Helper (for optional future user config accent overrides)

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
