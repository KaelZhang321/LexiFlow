import SwiftUI
import AppKit
import LexiFlowCore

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

enum Theme {
    // Editorial + Modern Intelligence 品牌色板（浅色 #F7F7FA / 深色 #151722）
    static let windowBackground = Color.dynamic(light: "#F7F7FA", dark: "#151722")
    static let content = Color.dynamic(light: "#FFFFFF", dark: "#1C1F2E")
    static let elevated = Color.dynamic(light: "#FFFFFF", dark: "#232739")
    static let textPrimary = Color.dynamic(light: "#161826", dark: "#F4F5FA")
    static let textSecondary = Color.dynamic(light: "#5E6275", dark: "#A6ABBF")
    static let textTertiary = Color.dynamic(light: "#8B8FA3", dark: "#767B90")
    static let accent = Color.dynamic(light: "#6875E5", dark: "#8B96FF")
    static let accentSoft = Color.dynamic(light: "#ECEEFC", dark: "#232845")
    static let separator = Color.dynamic(light: "#E8E9F0", dark: "#2C3146")
    static let fill = Color.dynamic(light: "#EEEFF5", dark: "#252A3E")
    static let success = Color.dynamic(light: "#1F9D7A", dark: "#34D399")
    static let warning = Color.dynamic(light: "#D9822B", dark: "#FBBF24")
    static let danger = Color.dynamic(light: "#D94A55", dark: "#FF6B74")

    /// 品牌辅助色：紫 / 高亮 / 深蓝
    static let brandPurple = Color.dynamic(light: "#8871E8", dark: "#A596FF")
    static let brandHighlight = Color.dynamic(light: "#A68AEF", dark: "#C3B3FF")
    static let brandDeep = Color.dynamic(light: "#3444A9", dark: "#9AA6FF")
    static let brandGradient = LinearGradient(
        colors: [Color.dynamic(light: "#6875E5", dark: "#8B96FF"), Color.dynamic(light: "#8871E8", dark: "#A596FF")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    static let heroGradient = LinearGradient(
        colors: [Color.dynamic(light: "#EEF0FD", dark: "#20243A"), Color.dynamic(light: "#F7F4FD", dark: "#1A1C31")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let posNoun = Color.dynamic(light: "#6875E5", dark: "#8B96FF")
    static let posVerb = Color.dynamic(light: "#1F9D7A", dark: "#34D399")
    static let posAdj = Color.dynamic(light: "#D9822B", dark: "#FBBF24")
    static let posAdv = Color.dynamic(light: "#8871E8", dark: "#C3B3FF")
    static let posOther = Color.dynamic(light: "#5E6275", dark: "#A6ABBF")

    static let panelWidth: CGFloat = 360
    static let panelMaxHeight: CGFloat = 520
    static let popoverWidth: CGFloat = 320
    static let mainMinWidth: CGFloat = 900
    static let mainMinHeight: CGFloat = 620
    static let mainIdealWidth: CGFloat = 1280
    static let mainIdealHeight: CGFloat = 850
    static let cardRadius: CGFloat = 16
    static let inputRadius: CGFloat = 14
    static let chipRadius: CGFloat = 8

    static func posColor(_ pos: String?) -> Color {
        guard let pos = pos?.lowercased() else { return posOther }
        if pos.contains("n.") || pos.contains("noun") { return posNoun }
        if pos.contains("v.") || pos.contains("verb") { return posVerb }
        if pos.contains("adj") { return posAdj }
        if pos.contains("adv") { return posAdv }
        return posOther
    }

    static func ratingColor(_ rating: ReviewRating) -> Color {
        switch rating {
        case .again: return danger
        case .hard: return warning
        case .good: return success
        case .easy: return accent
        }
    }

    static func ratingTint(_ rating: ReviewRating) -> Color {
        ratingColor(rating).opacity(0.13)
    }
}

struct CardBackground: ViewModifier {
    var padding: CGFloat = 18
    var cornerRadius: CGFloat = Theme.cardRadius

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Theme.content)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Theme.separator, lineWidth: 0.8)
            )
            .shadow(color: Color.black.opacity(0.035), radius: 10, x: 0, y: 3)
    }
}

extension View {
    func cardBackground(padding: CGFloat = 18, cornerRadius: CGFloat = Theme.cardRadius) -> some View {
        modifier(CardBackground(padding: padding, cornerRadius: cornerRadius))
    }

    /// 页面背景：浅色柔和灰紫、深色深蓝黑，带极轻的顶部品牌光晕。
    func editorialBackground() -> some View {
        background(
            ZStack {
                Theme.windowBackground
                LinearGradient(
                    colors: [Theme.accent.opacity(0.06), Color.clear],
                    startPoint: .topLeading,
                    endPoint: .center
                )
            }
            .ignoresSafeArea()
        )
    }

    func toastOverlay(_ message: String?) -> some View {
        overlay(alignment: .bottom) {
            if let message, !message.isEmpty {
                Text(message)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Theme.separator, lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                    .padding(.bottom, 22)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: message)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var fullWidth: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.8 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(configuration.isPressed ? 0.9 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(configuration.isPressed ? Theme.fill : Theme.fill.opacity(0.75))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(configuration.isPressed ? Theme.fill : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
