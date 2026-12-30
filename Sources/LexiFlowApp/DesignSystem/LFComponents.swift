import SwiftUI
import AppKit
import LexiFlowCore

// MARK: - Button Style

enum LFButtonVariant {
    case primary, secondary, ghost, danger
}

enum LFButtonSize {
    case small, regular, large, hero

    var height: CGFloat {
        switch self {
        case .small: return LFSpacing.controlSmall
        case .regular: return LFSpacing.controlRegular
        case .large: return LFSpacing.controlLarge
        case .hero: return LFSpacing.controlHero
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .small: return LFSpacing.sm
        case .regular: return LFSpacing.md
        case .large: return LFSpacing.lg
        case .hero: return LFSpacing.xl
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .small: return LFRadius.sm
        case .regular, .large: return LFRadius.md
        case .hero: return LFRadius.segmentContainer
        }
    }
}

struct LFButtonStyle: ButtonStyle {
    var variant: LFButtonVariant = .primary
    var size: LFButtonSize = .regular
    var fullWidth: Bool = false

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(font)
            .foregroundStyle(foregroundColor(pressed: pressed))
            .padding(.horizontal, size.horizontalPadding)
            .frame(height: size.height)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(backgroundColor(pressed: pressed))
            .clipShape(RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
                    .stroke(borderColor, lineWidth: contrast == .increased ? 1.5 : 1)
            )
            .scaleEffect(pressed && !reduceMotion ? 0.97 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.5)
            .contentShape(RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous))
            .onHover { isHovered = $0 }
            .animation(LFMotion.resolve(LFMotion.instant, reduceMotion: reduceMotion), value: pressed)
            .animation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion), value: isHovered)
    }

    private var font: Font {
        switch size {
        case .small: return LFFont.footnote(scale: scale, weight: variant == .primary ? .semibold : .medium)
        case .regular, .large: return LFFont.callout(scale: scale, weight: variant == .primary ? .semibold : .medium)
        case .hero: return LFFont.title3(scale: scale)
        }
    }

    private func foregroundColor(pressed: Bool) -> Color {
        switch variant {
        case .primary: return LFColor.textOnAccent
        case .secondary: return LFColor.textPrimary
        case .ghost: return LFColor.accent
        case .danger: return LFColor.danger
        }
    }

    private func backgroundColor(pressed: Bool) -> Color {
        switch variant {
        case .primary:
            if pressed { return LFColor.accentPressed }
            if isHovered { return LFColor.accentHover }
            return LFColor.accentFill
        case .secondary:
            if pressed { return LFColor.fillHover }
            if isHovered { return LFColor.fillHover }
            return LFColor.surface
        case .ghost:
            if pressed { return LFColor.fillHover }
            if isHovered { return LFColor.fill }
            return .clear
        case .danger:
            if pressed { return LFColor.tint(LFColor.danger, .medium) }
            if isHovered { return LFColor.tint(LFColor.danger, .soft) }
            return LFColor.dangerSoft
        }
    }

    private var borderColor: Color {
        switch variant {
        case .primary, .ghost: return .clear
        case .secondary: return LFColor.borderDefault
        case .danger: return LFColor.tint(LFColor.danger, .medium)
        }
    }
}

// MARK: - Icon Button (28×28 Hit Target + Mandatory Tooltip)

struct LFIconButton: View {
    let systemImage: String
    let tooltip: String
    var tint: Color = LFColor.textSecondary
    var active: Bool = false
    var size: CGFloat = 28
    var iconSize: CGFloat = 14
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? LFColor.accent : tint)
                .frame(width: max(28, size), height: max(28, size))
                .background(active ? LFColor.accentSoft : (isHovered ? LFColor.fillHover : .clear))
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion), value: isHovered)
        .help(tooltip)
        .accessibilityLabel(tooltip)
    }
}

// MARK: - Keycap

struct LFKeycap: View {
    let text: String
    var onAccent: Bool = false
    @Environment(\.lfFontScale) private var scale

    var body: some View {
        Text(text)
            .font(LFFont.keycap(scale: scale))
            .foregroundStyle(onAccent ? LFColor.textOnAccent.opacity(0.85) : LFColor.textTertiary)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(onAccent ? LFColor.textOnAccent.opacity(0.18) : LFColor.fill)
            .clipShape(RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous)
                    .stroke(onAccent ? .clear : LFColor.borderSubtle, lineWidth: 0.8)
            )
    }
}

// MARK: - Overline & Section Header

struct LFOverline: View {
    let title: String
    var count: Int? = nil
    var systemImage: String? = nil
    var tint: Color = LFColor.textTertiary
    @Environment(\.lfFontScale) private var scale

    var body: some View {
        HStack(spacing: LFSpacing.xs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(LFFont.caption(scale: scale, weight: .semibold))
                    .foregroundStyle(tint)
            }
            Text(count.map { "\(title) · \($0)" } ?? title)
                .font(LFFont.overline(scale: scale))
                .tracking(0.6)
                .foregroundStyle(tint)
        }
    }
}

struct LFSectionHeader<Accessory: View>: View {
    let title: String
    var count: Int? = nil
    var subtitle: String? = nil
    @ViewBuilder var accessory: () -> Accessory
    @Environment(\.lfFontScale) private var scale

    init(title: String, count: Int? = nil, subtitle: String? = nil, @ViewBuilder accessory: @escaping () -> Accessory = { EmptyView() }) {
        self.title = title
        self.count = count
        self.subtitle = subtitle
        self.accessory = accessory
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
            VStack(alignment: .leading, spacing: LFSpacing.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: LFSpacing.xs) {
                    Text(title)
                        .font(LFFont.title2(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                    if let count {
                        Text("\(count)")
                            .font(LFFont.caption(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.textTertiary)
                            .monospacedDigit()
                    }
                }
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
            }
            Spacer(minLength: LFSpacing.sm)
            accessory()
        }
    }
}

// MARK: - Badges

enum LFBadgeStyle {
    case pos(String?)
    case state(CardState, stability: Double, archived: Bool)
    case ai
    case mt
    case custom(text: String, color: Color)
}

struct LFBadge: View {
    let style: LFBadgeStyle
    @Environment(\.lfFontScale) private var scale
    @Environment(\.colorSchemeContrast) private var contrast

    private var increased: Bool { contrast == .increased }

    var body: some View {
        switch style {
        case .pos(let raw):
            let text = (raw ?? "").trimmed.isEmpty ? "释义" : (raw ?? "").trimmed
            let color = LFColor.posColor(raw)
            Text(text)
                .font(LFFont.caption(scale: scale, weight: .medium))
                .foregroundStyle(color)
                .padding(.horizontal, 6)
                .padding(.vertical, LFSpacing.xxs)
                .frame(minWidth: 32)
                .background(LFColor.tint(color, .soft, increasedContrast: increased))
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous))

        case .state(let state, let stability, let archived):
            let color = LFColor.cardStateColor(state: state, stability: stability, isArchived: archived)
            let label = LFColor.cardStateLabel(state: state, stability: stability, isArchived: archived)
            HStack(spacing: LFSpacing.xs) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(label)
                    .font(LFFont.caption(scale: scale, weight: .medium))
                    .foregroundStyle(color)
            }
            .padding(.horizontal, LFSpacing.sm)
            .padding(.vertical, LFSpacing.xxs)
            .background(LFColor.tint(color, .soft, increasedContrast: increased))
            .clipShape(Capsule())

        case .ai:
            HStack(spacing: 3) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10, weight: .semibold))
                Text("AI 生成")
                    .font(LFFont.caption(scale: scale, weight: .semibold))
            }
            .foregroundStyle(LFColor.ai)
            .padding(.horizontal, 7)
            .padding(.vertical, LFSpacing.xxs)
            .background(LFColor.aiSoft)
            .clipShape(Capsule())

        case .mt:
            Text("机翻")
                .font(LFFont.caption(scale: scale, weight: .medium))
                .foregroundStyle(LFColor.info)
                .padding(.horizontal, 6)
                .padding(.vertical, LFSpacing.xxs)
                .background(LFColor.infoSoft)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous))

        case .custom(let text, let color):
            Text(text)
                .font(LFFont.caption(scale: scale, weight: .medium))
                .foregroundStyle(color)
                .padding(.horizontal, 7)
                .padding(.vertical, LFSpacing.xxs)
                .background(LFColor.tint(color, .soft, increasedContrast: increased))
                .clipShape(Capsule())
        }
    }
}

// MARK: - Search Field

struct LFSearchField: View {
    @Binding var text: String
    var placeholder: String = "搜索…"
    var keycapHint: String? = nil
    var height: CGFloat = LFSpacing.controlRegular
    var cornerRadius: CGFloat = LFRadius.md
    var onSubmit: (() -> Void)? = nil
    var onClear: (() -> Void)? = nil

    @FocusState private var isFocused: Bool
    @Environment(\.lfFontScale) private var scale

    var body: some View {
        HStack(spacing: LFSpacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isFocused ? LFColor.accent : LFColor.textTertiary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(LFFont.callout(scale: scale))
                .foregroundStyle(LFColor.textPrimary)
                .focused($isFocused)
                .onSubmit { onSubmit?() }
            if !text.isEmpty {
                Button {
                    text = ""
                    onClear?()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(LFColor.textTertiary)
                }
                .buttonStyle(.plain)
                .help("清除搜索")
                .accessibilityLabel("清除搜索")
            } else if let keycapHint {
                LFKeycap(text: keycapHint)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: height)
        .background(LFColor.surfaceSunken)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(isFocused ? LFColor.accent : LFColor.borderSubtle, lineWidth: isFocused ? 1.5 : 1)
        )
        .shadow(color: isFocused ? LFColor.tint(LFColor.accent, .medium) : .clear, radius: 4, y: 0)
    }
}

// MARK: - Progress Ring & Bar

struct LFProgressRing: View {
    var progress: Double // 0...1
    var size: CGFloat = 72
    var lineWidth: CGFloat = 8
    var tint: Color = LFColor.accent
    var label: String? = nil
    var isComplete: Bool = false

    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .stroke(LFColor.fill, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(min(max(progress, 0), 1)))
                .stroke(
                    isComplete ? LFColor.success : tint,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(LFMotion.resolve(.easeOut(duration: 0.4), reduceMotion: reduceMotion), value: progress)

            if isComplete {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.32, weight: .bold))
                    .foregroundStyle(LFColor.success)
            } else if let label {
                Text(label)
                    .font(LFFont.callout(scale: scale, weight: .semibold).monospacedDigit())
                    .foregroundStyle(LFColor.textPrimary)
                    .contentTransition(.numericText())
            }
        }
        .frame(width: size, height: size)
    }
}

struct LFProgressBar: View {
    var progress: Double
    var height: CGFloat = 4
    var tint: Color = LFColor.accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LFColor.fill)
                Capsule()
                    .fill(tint)
                    .frame(width: max(0, geo.size.width * CGFloat(min(max(progress, 0), 1))))
                    .animation(LFMotion.resolve(.easeOut(duration: 0.3), reduceMotion: reduceMotion), value: progress)
            }
        }
        .frame(height: height)
    }
}

// MARK: - Skeleton (Delayed 250ms + Shimmer)

struct LFSkeletonBlock: View {
    var width: CGFloat? = nil
    var height: CGFloat = 14
    var cornerRadius: CGFloat = LFRadius.xs

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(LFColor.fill)
            .frame(width: width, height: height)
            .overlay {
                if !reduceMotion {
                    GeometryReader { geo in
                        LinearGradient(
                            colors: [.clear, LFColor.surface.opacity(0.45), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: max(40, geo.size.width * 0.5))
                        .offset(x: phase * geo.size.width)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .onAppear {
                        withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) {
                            phase = 1.4
                        }
                    }
                }
            }
    }
}

struct LFDelayedSkeleton<Content: View>: View {
    let isLoading: Bool
    @ViewBuilder var skeleton: () -> Content
    @State private var visible = false

    var body: some View {
        Group {
            if isLoading && visible {
                skeleton()
                    .transition(.opacity)
            }
        }
        .task(id: isLoading) {
            if isLoading {
                try? await Task.sleep(for: .milliseconds(250))
                if !Task.isCancelled && isLoading {
                    visible = true
                }
            } else {
                visible = false
            }
        }
    }
}

// MARK: - Actionable Toast

struct LFToastItem: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let actionTitle: String?
    let duration: TimeInterval
    let action: (() -> Void)?

    static func == (lhs: LFToastItem, rhs: LFToastItem) -> Bool {
        lhs.id == rhs.id
    }
}

struct LFToastOverlay: ViewModifier {
    let item: LFToastItem?
    let onDismiss: () -> Void

    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let item {
                    HStack(spacing: LFSpacing.md) {
                        Text(item.message)
                            .font(LFFont.callout(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.textPrimary)
                        if let actionTitle = item.actionTitle, let action = item.action {
                            Rectangle()
                                .fill(LFColor.borderDefault)
                                .frame(width: 1, height: 14)
                            Button {
                                action()
                                onDismiss()
                            } label: {
                                Text(actionTitle)
                                    .font(LFFont.callout(scale: scale, weight: .semibold))
                                    .foregroundStyle(LFColor.accent)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, LFSpacing.lg)
                    .frame(height: 36)
                    .background {
                        if reduceTransparency {
                            Capsule().fill(LFColor.surfaceRaised)
                        } else {
                            Capsule().fill(.regularMaterial)
                        }
                    }
                    .overlay(Capsule().stroke(LFColor.borderSubtle, lineWidth: 1))
                    .shadow(color: Color.hex(0x141726, opacity: 0.16), radius: 24, y: 8)
                    .padding(.bottom, LFSpacing.xxl)
                    .onHover { isHovered = $0 }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                    .task(id: item.id) {
                        var remaining = item.duration
                        while remaining > 0 {
                            try? await Task.sleep(for: .milliseconds(200))
                            if Task.isCancelled { return }
                            if !isHovered { remaining -= 0.2 }
                        }
                        onDismiss()
                    }
                }
            }
            .animation(LFMotion.resolve(LFMotion.page, reduceMotion: reduceMotion), value: item?.id)
    }
}

extension View {
    func lfToast(_ item: LFToastItem?, onDismiss: @escaping () -> Void) -> some View {
        modifier(LFToastOverlay(item: item, onDismiss: onDismiss))
    }
}

// MARK: - Empty State & Inline Error

struct LFEmptyState: View {
    let systemImage: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    @Environment(\.lfFontScale) private var scale

    var body: some View {
        VStack(spacing: LFSpacing.md) {
            Spacer(minLength: LFSpacing.xxl)
            ZStack {
                Circle()
                    .fill(LFColor.accentSoft)
                    .frame(width: 64, height: 64)
                Image(systemName: systemImage)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 28, weight: .regular))
                    .foregroundStyle(LFColor.accent)
            }
            Text(title)
                .font(LFFont.title3(scale: scale))
                .foregroundStyle(LFColor.textPrimary)
            Text(message)
                .font(LFFont.callout(scale: scale))
                .foregroundStyle(LFColor.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
                    .padding(.top, LFSpacing.xs)
            }
            Spacer(minLength: LFSpacing.huge)
            Spacer(minLength: LFSpacing.xxl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(LFSpacing.xxl)
    }
}

struct LFInlineError: View {
    let message: String
    var isWarning: Bool = false
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    @Environment(\.lfFontScale) private var scale

    var body: some View {
        let color = isWarning ? LFColor.warning : LFColor.danger
        let bg = isWarning ? LFColor.warningSoft : LFColor.dangerSoft
        HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
            Image(systemName: isWarning ? "exclamationmark.triangle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(color)
            Text(message)
                .font(LFFont.callout(scale: scale))
                .foregroundStyle(LFColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            }
        }
        .padding(.horizontal, LFSpacing.md)
        .padding(.vertical, 10)
        .background(bg)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                .stroke(LFColor.tint(color, .medium), lineWidth: 1)
        )
    }
}

// MARK: - Domain Display Primitives (MetaChip / SourceBadge / DefinitionList / StatCard)

struct MetaChip: View {
    let text: String
    var tint: Color = LFColor.textSecondary
    var softBackground: Color? = nil
    @Environment(\.lfFontScale) private var scale

    var body: some View {
        Text(text)
            .font(LFFont.caption(scale: scale, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(softBackground ?? LFColor.fill)
            .clipShape(Capsule())
    }
}

struct SourceBadge: View {
    let source: DictionarySourceInfo
    var body: some View {
        MetaChip(text: source.name, tint: LFColor.textTertiary)
            .accessibilityLabel("来源 \(source.name)，许可 \(source.license)")
    }
}

struct DefinitionListView: View {
    let groups: [DefinitionGroup]
    var compact: Bool = false
    var maxSensesPerGroup: Int = 8
    var serif: Bool = false
    @Environment(\.lfFontScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? LFSpacing.sm : LFSpacing.md) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: compact ? 4 : 6) {
                    HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                        LFBadge(style: .pos(group.pos))
                            .frame(width: compact ? 40 : 44, alignment: .leading)
                        if let first = group.senses.first {
                            Text(first)
                                .font(compact ? LFFont.callout(scale: scale, weight: .medium) : LFFont.body(scale: scale, weight: .medium, serif: serif))
                                .foregroundStyle(LFColor.textPrimary)
                                .lfBodyLineSpacing()
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                    if group.senses.count > 1 {
                        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
                            ForEach(Array(group.senses.dropFirst().prefix(maxSensesPerGroup - 1).enumerated()), id: \.offset) { index, sense in
                                HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                                    Text("\(index + 2).")
                                        .font(LFFont.caption(scale: scale, weight: .medium).monospacedDigit())
                                        .foregroundStyle(LFColor.textTertiary)
                                        .frame(width: compact ? 40 : 44, alignment: .trailing)
                                    Text(sense)
                                        .font(compact ? LFFont.callout(scale: scale) : LFFont.body(scale: scale, weight: .regular, serif: serif))
                                        .foregroundStyle(LFColor.textPrimary)
                                        .lfBodyLineSpacing()
                                        .fixedSize(horizontal: false, vertical: true)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let systemImage: String
    var tint: Color = LFColor.accent
    var caption: String? = nil
    var captionTint: Color? = nil

    @Environment(\.lfFontScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(tint)
                Text(title)
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                Spacer(minLength: 0)
            }
            Text(value)
                .font(LFFont.stat(scale: scale))
                .foregroundStyle(LFColor.textPrimary)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            if let caption {
                Text(caption)
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(captionTint ?? LFColor.textTertiary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e1)
        .accessibilityElement(children: .combine)
    }
}
