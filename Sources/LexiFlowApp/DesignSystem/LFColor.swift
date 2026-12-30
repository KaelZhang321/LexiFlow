import SwiftUI
import AppKit
import LexiFlowCore

// MARK: - Environment Keys

private struct LFFontScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1.0
}

private struct LFAccentStyleKey: EnvironmentKey {
    static let defaultValue: String = "indigo"
}

extension EnvironmentValues {
    var lfFontScale: CGFloat {
        get { self[LFFontScaleKey.self] }
        set { self[LFFontScaleKey.self] = newValue }
    }

    var lfAccentStyle: String {
        get { self[LFAccentStyleKey.self] }
        set { self[LFAccentStyleKey.self] = newValue }
    }
}

// MARK: - Color Helpers

extension NSColor {
    convenience init?(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let rgba = UInt64(value, radix: 16) else { return nil }
        let r = CGFloat((rgba & 0xFF0000) >> 16) / 255.0
        let g = CGFloat((rgba & 0x00FF00) >> 8) / 255.0
        let b = CGFloat(rgba & 0x0000FF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }
}

extension Color {
    static func dynamic(light: String, dark: String) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light) ?? .labelColor
        })
    }

    static func hex(_ value: UInt32, opacity: Double = 1.0) -> Color {
        Color(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255.0,
            green: Double((value >> 8) & 0xFF) / 255.0,
            blue: Double(value & 0xFF) / 255.0,
            opacity: opacity
        )
    }
}

// MARK: - Design System Colors (WCAG AA Verified)

enum LFColor {
    /// 动态品牌开关：当设置为 "system" 时跟随 macOS 系统强调色。
    @MainActor static var useSystemAccent: Bool = false

    // MARK: Brand
    static let brandIndigo = Color.dynamic(light: "#5561E0", dark: "#8F99FF")
    static let brandIndigoFill = Color.dynamic(light: "#5561E0", dark: "#5B67E8")
    static let brandIndigoHover = Color.dynamic(light: "#4A55D1", dark: "#A3ACFF")
    static let brandIndigoPressed = Color.dynamic(light: "#414BC2", dark: "#7C87F5")
    static let brandIndigoSoft = Color.dynamic(light: "#EEF0FD", dark: "#252A4A")
    static let brandIndigoSoftText = Color.dynamic(light: "#4A55D1", dark: "#A3ACFF")
    static let brandIndigoBorder = Color.dynamic(light: "#D7DBFA", dark: "#3A4175")

    static var accent: Color {
        MainActor.assumeIsolated { useSystemAccent } ? Color.accentColor : brandIndigo
    }
    static var accentFill: Color {
        MainActor.assumeIsolated { useSystemAccent } ? Color.accentColor : brandIndigoFill
    }
    static var accentHover: Color {
        MainActor.assumeIsolated { useSystemAccent } ? Color.accentColor.opacity(0.88) : brandIndigoHover
    }
    static var accentPressed: Color {
        MainActor.assumeIsolated { useSystemAccent } ? Color.accentColor.opacity(0.76) : brandIndigoPressed
    }
    static var accentSoft: Color {
        MainActor.assumeIsolated { useSystemAccent } ? Color.accentColor.opacity(0.12) : brandIndigoSoft
    }
    static var accentSoftText: Color {
        MainActor.assumeIsolated { useSystemAccent } ? Color.accentColor : brandIndigoSoftText
    }
    static var accentBorder: Color {
        MainActor.assumeIsolated { useSystemAccent } ? Color.accentColor.opacity(0.32) : brandIndigoBorder
    }

    static let brandGradient = LinearGradient(
        colors: [Color.dynamic(light: "#5561E0", dark: "#8F99FF"), Color.dynamic(light: "#7C4DEB", dark: "#B095FF")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let heroGradient = LinearGradient(
        colors: [Color.dynamic(light: "#EEF0FD", dark: "#1E2238"), Color.dynamic(light: "#F5F2FD", dark: "#181B2C")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    // MARK: Neutral
    static let bgWindow = Color.dynamic(light: "#F6F7FB", dark: "#12141D")
    static let bgSidebar = Color.dynamic(light: "#EEF0F6", dark: "#161925")
    static let surface = Color.dynamic(light: "#FFFFFF", dark: "#1A1D29")
    static let surfaceRaised = Color.dynamic(light: "#FFFFFF", dark: "#212536")
    static let surfaceSunken = Color.dynamic(light: "#EEF0F6", dark: "#262A3C")
    static let fill = surfaceSunken
    static let fillHover = Color.dynamic(light: "#E6E9F2", dark: "#2D3247")

    static let borderSubtle = Color.dynamic(light: "#E6E8F0", dark: "#2A2F42")
    static let borderDefault = Color.dynamic(light: "#D9DCE6", dark: "#363C53")

    static let textPrimary = Color.dynamic(light: "#141726", dark: "#F2F3F8")
    static let textSecondary = Color.dynamic(light: "#51576C", dark: "#AEB3C6")
    static let textTertiary = Color.dynamic(light: "#686D82", dark: "#868BA2")
    static let textDisabled = Color.dynamic(light: "#9A9EB0", dark: "#5D6278")
    static let textOnAccent = Color.hex(0xFFFFFF)

    // MARK: Semantic
    static let success = Color.dynamic(light: "#0F8263", dark: "#3DD6A0")
    static let successSoft = Color.dynamic(light: "#E8F6F1", dark: "#143329")
    static let warning = Color.dynamic(light: "#A65C0B", dark: "#F6B547")
    static let warningSoft = Color.dynamic(light: "#FDF3E6", dark: "#3A2C12")
    static let danger = Color.dynamic(light: "#C2334A", dark: "#FF6E7A")
    static let dangerSoft = Color.dynamic(light: "#FDEDEF", dark: "#3D1C22")
    static let info = Color.dynamic(light: "#2370C9", dark: "#6CB2FF")
    static let infoSoft = Color.dynamic(light: "#EAF2FC", dark: "#15283F")
    static let ai = Color.dynamic(light: "#7C4DEB", dark: "#B095FF")
    static let aiSoft = Color.dynamic(light: "#F3EEFE", dark: "#2A2246")

    // MARK: POS (Part of Speech — distinct from Semantic)
    static let posNoun = Color.dynamic(light: "#5561E0", dark: "#8F99FF")
    static let posVerb = Color.dynamic(light: "#0B7F86", dark: "#45C7CF")
    static let posAdj = Color.dynamic(light: "#B8327A", dark: "#F27BB8")
    static let posAdv = Color.dynamic(light: "#9A5B00", dark: "#E8A94A")
    static let posOther = Color.dynamic(light: "#51576C", dark: "#AEB3C6")

    // MARK: Relations (distinct from Error Red)
    static let synonym = Color.dynamic(light: "#0B7F86", dark: "#45C7CF")
    static let antonym = Color.dynamic(light: "#B4502A", dark: "#F09A72")
    static let collocation = Color.dynamic(light: "#5561E0", dark: "#8F99FF")

    // MARK: Stage / Overlay (Dark theater for Lesson & Screenshot)
    static let stageBackground = Color.hex(0x0E1017)
    static let stageGradientStart = Color.hex(0x121C33)
    static let stageGradientEnd = Color.hex(0x141229)
    static let stageForeground = Color.hex(0xFFFFFF)
    static let stageForegroundMuted = Color.hex(0xFFFFFF, opacity: 0.72)
    static let stageSurface = Color.hex(0xFFFFFF, opacity: 0.08)
    static let scrim = Color.hex(0x0A0C12, opacity: 0.45)

    // MARK: Standardized Opacity Tints
    enum Tint: Double {
        case subtle = 0.08
        case soft = 0.12
        case medium = 0.20
        case strong = 0.32
    }

    static func tint(_ color: Color, _ level: Tint, increasedContrast: Bool = false) -> Color {
        if increasedContrast && level == .soft {
            return color.opacity(Tint.medium.rawValue)
        }
        return color.opacity(level.rawValue)
    }

    static func border(increasedContrast: Bool) -> Color {
        increasedContrast ? borderDefault : borderSubtle
    }

    static func tertiary(increasedContrast: Bool) -> Color {
        increasedContrast ? textSecondary : textTertiary
    }

    static func posColor(_ pos: String?) -> Color {
        guard let pos = pos?.lowercased() else { return posOther }
        if pos.contains("n.") || pos.contains("noun") { return posNoun }
        if pos.contains("v.") || pos.contains("verb") { return posVerb }
        if pos.contains("adj") { return posAdj }
        if pos.contains("adv") { return posAdv }
        return posOther
    }

    static func rootColor(_ kind: RootAffix.Kind) -> Color {
        switch kind {
        case .prefix: return posNoun
        case .root: return posVerb
        case .suffix: return posAdj
        case .note: return textTertiary
        }
    }

    static func ratingColor(_ rating: ReviewRating) -> Color {
        switch rating {
        case .again: return danger
        case .hard: return warning
        case .good: return success
        case .easy: return accent
        }
    }

    static func cardStateColor(state: CardState, stability: Double, isArchived: Bool = false) -> Color {
        if isArchived { return textTertiary }
        switch state {
        case .new: return info
        case .learning, .relearning: return warning
        case .review: return stability >= 21.0 ? success : accent
        }
    }

    static func cardStateLabel(state: CardState, stability: Double, isArchived: Bool = false) -> String {
        if isArchived { return "已归档" }
        switch state {
        case .new: return "新词"
        case .learning, .relearning: return "学习中"
        case .review: return stability >= 21.0 ? "已掌握" : "复习中"
        }
    }
}
