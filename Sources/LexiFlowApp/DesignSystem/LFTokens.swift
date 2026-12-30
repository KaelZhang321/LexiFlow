import SwiftUI

// MARK: - Typography Scale (9 Levels + Display / Utility)

enum LFFont {
    static func wordFocus(scale: CGFloat = 1) -> Font { .system(size: 44 * scale, weight: .bold, design: .serif) }
    static func wordHero(scale: CGFloat = 1) -> Font { .system(size: 34 * scale, weight: .bold, design: .serif) }
    static func wordMedium(scale: CGFloat = 1) -> Font { .system(size: 28 * scale, weight: .bold, design: .serif) }
    static func wordCompact(scale: CGFloat = 1) -> Font { .system(size: 22 * scale, weight: .semibold, design: .serif) }

    static func title1(scale: CGFloat = 1) -> Font { .system(size: 22 * scale, weight: .bold) }
    static func title2(scale: CGFloat = 1) -> Font { .system(size: 17 * scale, weight: .semibold) }
    static func title3(scale: CGFloat = 1) -> Font { .system(size: 15 * scale, weight: .semibold) }

    static func bodyLarge(scale: CGFloat = 1, serif: Bool = false) -> Font {
        .system(size: 15 * scale, weight: .regular, design: serif ? .serif : .default)
    }
    static func body(scale: CGFloat = 1, weight: Font.Weight = .regular, serif: Bool = false) -> Font {
        .system(size: 14 * scale, weight: weight, design: serif ? .serif : .default)
    }
    static func callout(scale: CGFloat = 1, weight: Font.Weight = .regular) -> Font {
        .system(size: 13 * scale, weight: weight)
    }
    static func footnote(scale: CGFloat = 1, weight: Font.Weight = .regular) -> Font {
        .system(size: 12 * scale, weight: weight)
    }
    static func caption(scale: CGFloat = 1, weight: Font.Weight = .medium) -> Font {
        .system(size: 11 * scale, weight: weight)
    }
    static func overline(scale: CGFloat = 1) -> Font {
        .system(size: 11 * scale, weight: .semibold)
    }

    static func stat(scale: CGFloat = 1) -> Font {
        .system(size: 28 * scale, weight: .semibold, design: .rounded).monospacedDigit()
    }
    static func statCompact(scale: CGFloat = 1) -> Font {
        .system(size: 20 * scale, weight: .semibold, design: .rounded).monospacedDigit()
    }
    static func phonetic(scale: CGFloat = 1) -> Font {
        .system(size: 14 * scale, weight: .regular)
    }
    static func keycap(scale: CGFloat = 1) -> Font {
        .system(size: 11 * scale, weight: .medium, design: .monospaced)
    }
    static func mono(scale: CGFloat = 1, size: CGFloat = 12, weight: Font.Weight = .regular) -> Font {
        .system(size: size * scale, weight: weight, design: .monospaced)
    }
}

// MARK: - Spacing Grid (4pt Base)

enum LFSpacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
    static let xxxl: CGFloat = 32
    static let huge: CGFloat = 48

    static let readingMaxWidth: CGFloat = 760
    static let dashboardMaxWidth: CGFloat = 1120
    static let focusCardMaxWidth: CGFloat = 680

    static let controlSmall: CGFloat = 24
    static let controlRegular: CGFloat = 30
    static let controlLarge: CGFloat = 36
    static let controlHero: CGFloat = 44

    static let listRowSingle: CGFloat = 36
    static let listRowDouble: CGFloat = 52
    static let listRowTriple: CGFloat = 64

    static let panelWidth: CGFloat = 380
    static let panelMaxHeight: CGFloat = 420
    static let popoverWidth: CGFloat = 340
    static let mainMinWidth: CGFloat = 960
    static let mainMinHeight: CGFloat = 640
    static let mainIdealWidth: CGFloat = 1280
    static let mainIdealHeight: CGFloat = 820
}

// MARK: - Corner Radii (5 Levels)

enum LFRadius {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 6
    static let md: CGFloat = 8
    static let lg: CGFloat = 12
    static let xl: CGFloat = 16
    static let segmentContainer: CGFloat = 10
    static let segmentItem: CGFloat = 7
}

// MARK: - Elevation

enum LFElevation {
    case e0 // flat card with 1pt border
    case e1 // subtly raised clickable / stat card
    case e2 // popover / dropdown / lifted hover card
    case e3 // floating panel / toast / command palette
}

struct LFElevationModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    let level: LFElevation
    let cornerRadius: CGFloat

    private var increasedContrast: Bool { contrast == .increased }

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let bg: Color = {
            switch level {
            case .e0: return LFColor.surface
            case .e1: return isDark ? LFColor.surfaceRaised : LFColor.surface
            case .e2, .e3: return LFColor.surfaceRaised
            }
        }()
        let borderWidth: CGFloat = increasedContrast ? 1.5 : 1.0
        content
            .background(bg)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(LFColor.border(increasedContrast: increasedContrast), lineWidth: borderWidth)
            )
            .shadow(
                color: shadowColor(isDark: isDark),
                radius: shadowRadius,
                x: 0,
                y: shadowY
            )
    }

    private func shadowColor(isDark: Bool) -> Color {
        switch level {
        case .e0: return .clear
        case .e1: return isDark ? .clear : Color.hex(0x141726, opacity: 0.04)
        case .e2: return isDark ? Color.hex(0x000000, opacity: 0.40) : Color.hex(0x141726, opacity: 0.10)
        case .e3: return isDark ? Color.hex(0x000000, opacity: 0.50) : Color.hex(0x141726, opacity: 0.16)
        }
    }

    private var shadowRadius: CGFloat {
        switch level {
        case .e0: return 0
        case .e1: return 8
        case .e2: return 24
        case .e3: return 32
        }
    }

    private var shadowY: CGFloat {
        switch level {
        case .e0: return 0
        case .e1: return 2
        case .e2: return 8
        case .e3: return 12
        }
    }
}

// MARK: - Motion

enum LFMotion {
    static let instant = Animation.linear(duration: 0.08)
    static let fast = Animation.easeOut(duration: 0.15)
    static let base = Animation.spring(response: 0.32, dampingFraction: 0.86)
    static let emphasis = Animation.spring(response: 0.45, dampingFraction: 0.78)
    static let exit = Animation.easeIn(duration: 0.12)
    static let page = Animation.easeOut(duration: 0.20)

    static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.12) : animation
    }
}

// MARK: - View Modifiers

extension View {
    func lfCard(
        padding: CGFloat = LFSpacing.xl,
        cornerRadius: CGFloat = LFRadius.lg,
        elevation: LFElevation = .e0
    ) -> some View {
        self
            .padding(padding)
            .modifier(LFElevationModifier(level: elevation, cornerRadius: cornerRadius))
    }

    func lfBodyLineSpacing() -> some View {
        self.lineSpacing(5)
    }

    func lfBodyLargeLineSpacing() -> some View {
        self.lineSpacing(6)
    }
}
