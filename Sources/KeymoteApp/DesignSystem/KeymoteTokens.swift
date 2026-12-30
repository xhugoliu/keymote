import SwiftUI

/// Unified Keymote visual design tokens inspired by CrAnE / acex:
/// - **1A Achromatic CrAnE Monochrome**: black / gray / off-white luminance hierarchy and ink↔paper inversion,
///   reserving restrained micro-signals solely for modifier latch states (sticky / locked) and permission alerts.
/// - **2B Gentle macOS Minimalism**: strict 2pt/4pt spacing scale, mathematically concentric continuous radii
///   (`outer = inner + inset`), crisp `0.75–1.5 pt` hairlines, no nested capsules, no neon glows, and standard
///   sans + monospace typography (zero `.rounded`).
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
        let scrollbarThumb: Color
        let scrollbarThumbHover: Color
        let scrollbarTrackHover: Color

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
            warning: Color(red: 0.70, green: 0.42, blue: 0.18),               // Editorial terracotta
            scrollbarThumb: Color(white: 0.090).opacity(0.22),
            scrollbarThumbHover: Color(white: 0.090).opacity(0.50),
            scrollbarTrackHover: Color(white: 0.090).opacity(0.06)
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
            warning: Overlay.signalWarning,                                   // #D1945C
            scrollbarThumb: Color(white: 0.933).opacity(0.24),
            scrollbarThumbHover: Color(white: 0.933).opacity(0.52),
            scrollbarTrackHover: Color(white: 0.933).opacity(0.08)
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

    // MARK: - Geometry Metrics (2pt Micro / 4pt Module, Concentric Continuous Radii, 3 Stroke Tiers)

    enum Space {
        static let xxxs: CGFloat = 2   // Micro gaps: stacked title/subtitle, badge vertical inset, corner cues
        static let xxs: CGFloat = 4    // Tight inset: segmented control shell, compact control padding, dense gaps
        static let xs: CGFloat = 6     // Compact gap: keycap grid gap, gesture well gap, chrome bar vertical inset
        static let sm: CGFloat = 8     // Standard inset: cards, popover rows, dropdown triggers, section headers
        static let md: CGFloat = 12    // Panel inset: OSK panel padding, popover section gap, chrome bar horizontal
        static let lg: CGFloat = 16    // Surface inset: popover outer padding, shadow canvas bleed
        static let xl: CGFloat = 24    // Screen inset: canonical floating overlay margin from display edge
    }

    enum Radius {
        static let xs: CGFloat = 4     // Inline badges, compact buttons, segmented inner chips, latch tags
        static let sm: CGFloat = 6     // Keycaps, gesture wells, standard buttons, tab chips, vertical page rail
        static let md: CGFloat = 8     // Segmented shells (4+4), popover rows (4+4), dropdown triggers
        static let lg: CGFloat = 10    // Overlay tab bar (6+4), bottom chrome bars (4+6)
        static let xl: CGFloat = 14    // Gesture cards (6+8), floating center toast
        static let panel: CGFloat = 18 // Top-level floating panels wrapping Radius.sm tiles at Space.md inset (6+12)

        /// Mathematically concentric outer corner radius for a container with uniform `inset` around `inner`-radius children.
        static func concentric(inner: CGFloat, inset: CGFloat) -> CGFloat {
            inner + inset
        }
    }

    /// Semantic layout & chrome geometry shared across overlays and popover so margins and concentric corners never drift.
    enum Layout {
        /// Canonical visual distance between any floating overlay/bar and the display's visible edge.
        static let screenEdge: CGFloat = Space.xl           // 24 pt

        /// Transparent canvas padding around shadowed `NSPanel` content covering the full 3σ Gaussian tail
        /// (`ceil((panelRadius * 3 + panelY) / 4) * 4 = 40 pt`) so shadows fade to exact 0% alpha on pure white.
        static let shadowCanvasPad: CGFloat = ceil((Shadow.panelRadius * 3.0 + Shadow.panelY) / 4.0) * 4.0

        /// Shared floating chrome bar metrics (Layer Pill, Overview Footer, Grid Pointer Legend).
        static let chromeBarPadX: CGFloat = Space.md        // 12 pt
        static let chromeBarPadY: CGFloat = Space.xs        // 6 pt
        static let chromeBarRadius: CGFloat = Radius.concentric(inner: Radius.xs, inset: Space.xs) // 10 pt

        /// Shared popover segmented control metrics (Layer switcher, Voice routing mode).
        static let segmentedInset: CGFloat = Space.xxs      // 4 pt (equal on all 4 sides)
        static let segmentedInnerRadius: CGFloat = Radius.xs // 4 pt
        static let segmentedOuterRadius: CGFloat = Radius.concentric(inner: Radius.xs, inset: Space.xxs) // 8 pt

        /// Shared overlay tab bar metrics (Overview top bar).
        static let tabBarInset: CGFloat = Space.xxs         // 4 pt (equal on all 4 sides)
        static let tabBarInnerRadius: CGFloat = Radius.sm   // 6 pt
        static let tabBarOuterRadius: CGFloat = Radius.concentric(inner: Radius.sm, inset: Space.xxs) // 10 pt

        /// Shared gesture card metrics (Overview 13-key cards).
        static let cardInset: CGFloat = Space.sm            // 8 pt (equal on all 4 sides)
        static let cardInnerRadius: CGFloat = Radius.sm     // 6 pt
        static let cardOuterRadius: CGFloat = Radius.concentric(inner: Radius.sm, inset: Space.sm) // 14 pt

        /// Shared popover bordered action row metrics (permissions / external commands / driver alert).
        static let actionRowLeadingPad: CGFloat = Space.sm  // 8 pt (text side)
        static let actionRowControlPad: CGFloat = Space.xxs // 4 pt (top = bottom = trailing around compact button)
        static let actionRowInnerRadius: CGFloat = Radius.xs // 4 pt (compact button)
        static let actionRowOuterRadius: CGFloat = Radius.concentric(inner: Radius.xs, inset: Space.xxs) // 8 pt

        /// Shared floating tool panel metrics (Virtual Keyboard).
        static let panelInset: CGFloat = Space.md           // 12 pt (equal on all 4 sides)
        static let panelInnerRadius: CGFloat = Radius.sm    // 6 pt (keycaps, page rail, IME tile)
        static let panelOuterRadius: CGFloat = Radius.concentric(inner: Radius.sm, inset: Space.md) // 18 pt

        /// Compact button / control canonical minimum height (aligns compact buttons with ellipsis menu trigger).
        static let compactControlHeight: CGFloat = 22

        /// Settings window geometry (strict 2pt/4pt module & exact concentric corners).
        static let settingsSidebarWidth: CGFloat = 172
        static let settingsHeaderHeight: CGFloat = 52
        static let settingsControlHeight: CGFloat = 28
        static let settingsIconButtonSize: CGFloat = 28
        static let settingsRemoteStageWidth: CGFloat = 284
        static let settingsCardInset: CGFloat = Space.md                                              // 12 pt
        static let settingsCardOuterRadius: CGFloat = Radius.concentric(inner: Radius.xs, inset: Space.md) // 16 pt
        static let settingsStatusDotSize: CGFloat = 6

        /// Custom CrAnE floating overlay scrollbar metrics (strict 2pt/4pt module, zero classic gutter).
        static let scrollbarThickness: CGFloat = 4
        static let scrollbarHoverThickness: CGFloat = 6
        static let scrollbarInset: CGFloat = Space.xxs        // 4 pt from edge
        static let scrollbarMinThumbLength: CGFloat = 32
        static let scrollbarHitWidth: CGFloat = 14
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

        static let remotePaperColor = Color.black.opacity(0.20)
        static let remotePaperRadius: CGFloat = 14
        static let remotePaperY: CGFloat = 6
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

// MARK: - Shared CrAnE Monochrome Button Style (Menu Bar Popover & Settings Window)

struct KMMonochromeButtonStyle: ButtonStyle {
    let palette: KM.PopoverPalette
    var warningHighlight: Bool = false
    var prominent: Bool = false
    var muted: Bool = false
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let radius = compact ? KM.Layout.actionRowInnerRadius : KM.Radius.sm
        let fg: Color = if prominent {
            palette.activeInk
        } else if warningHighlight {
            palette.warning
        } else if muted {
            palette.inkSecondary
        } else {
            palette.inkPrimary
        }

        let bg: Color = if prominent {
            configuration.isPressed ? palette.activeFill.opacity(0.82) : palette.activeFill
        } else {
            configuration.isPressed ? palette.surface : palette.surfaceRaised
        }

        let border: Color = if prominent {
            palette.activeFill
        } else if warningHighlight {
            palette.warning.opacity(0.60)
        } else {
            palette.line
        }

        return configuration.label
            .font(compact ? KM.TypeScale.caption(.medium) : KM.TypeScale.label(.medium))
            .foregroundStyle(fg)
            .padding(.horizontal, compact ? KM.Space.sm : KM.Space.md)
            .padding(.vertical, compact ? KM.Space.xxs : KM.Space.xs)
            .frame(minHeight: compact ? KM.Layout.compactControlHeight : KM.Layout.settingsControlHeight)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(bg)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(border, lineWidth: KM.Stroke.hairline)
                    )
            )
    }
}
