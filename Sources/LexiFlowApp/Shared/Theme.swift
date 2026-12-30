import SwiftUI
import AppKit
import LexiFlowCore

/// 兼容别名层：所有颜色、间距、圆角与控件样式统一由 DesignSystem（LFColor / LFFont / LFSpacing / LFRadius / LFMotion）驱动。
enum Theme {
    static let windowBackground = LFColor.bgWindow
    static let content = LFColor.surface
    static let textPrimary = LFColor.textPrimary
    static let textSecondary = LFColor.textSecondary
    static let textTertiary = LFColor.textTertiary
    static var accent: Color { LFColor.accent }
    static var accentSoft: Color { LFColor.accentSoft }
    static let separator = LFColor.borderSubtle
    static let fill = LFColor.fill
    static let success = LFColor.success
    static let warning = LFColor.warning
    static let danger = LFColor.danger
    static let info = LFColor.info
    static let ai = LFColor.ai

    static let brandGradient = LFColor.brandGradient
    static let heroGradient = LFColor.heroGradient

    static let posNoun = LFColor.posNoun
    static let posVerb = LFColor.posVerb
    static let posAdj = LFColor.posAdj
    static let posAdv = LFColor.posAdv
    static let posOther = LFColor.posOther

    static let panelWidth: CGFloat = LFSpacing.panelWidth
    static let panelMaxHeight: CGFloat = LFSpacing.panelMaxHeight
    static let popoverWidth: CGFloat = LFSpacing.popoverWidth
    static let mainMinWidth: CGFloat = LFSpacing.mainMinWidth
    static let mainMinHeight: CGFloat = LFSpacing.mainMinHeight
    static let mainIdealWidth: CGFloat = LFSpacing.mainIdealWidth
    static let mainIdealHeight: CGFloat = LFSpacing.mainIdealHeight
    static let cardRadius: CGFloat = LFRadius.lg

    static func posColor(_ pos: String?) -> Color { LFColor.posColor(pos) }
    static func ratingColor(_ rating: ReviewRating) -> Color { LFColor.ratingColor(rating) }
    static func ratingTint(_ rating: ReviewRating) -> Color { LFColor.tint(LFColor.ratingColor(rating), .soft) }
}

extension View {
    func cardBackground(padding: CGFloat = LFSpacing.xl, cornerRadius: CGFloat = LFRadius.lg) -> some View {
        lfCard(padding: padding, cornerRadius: cornerRadius, elevation: .e0)
    }

    func editorialBackground() -> some View {
        background(LFColor.bgWindow.ignoresSafeArea())
    }

    func toastOverlay(_ message: String?) -> some View {
        overlay(alignment: .bottom) {
            if let message, !message.isEmpty {
                Text(message)
                    .font(LFFont.callout(weight: .medium))
                    .foregroundStyle(LFColor.textPrimary)
                    .padding(.horizontal, LFSpacing.lg)
                    .frame(height: 36)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().stroke(LFColor.borderSubtle, lineWidth: 1))
                    .shadow(color: Color.hex(0x141726, opacity: 0.16), radius: 24, y: 8)
                    .padding(.bottom, LFSpacing.xxl)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(LFMotion.page, value: message)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var fullWidth: Bool = false
    func makeBody(configuration: Configuration) -> some View {
        LFButtonStyle(variant: .primary, size: .regular, fullWidth: fullWidth).makeBody(configuration: configuration)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        LFButtonStyle(variant: .secondary, size: .regular).makeBody(configuration: configuration)
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        LFButtonStyle(variant: .ghost, size: .small).makeBody(configuration: configuration)
    }
}
