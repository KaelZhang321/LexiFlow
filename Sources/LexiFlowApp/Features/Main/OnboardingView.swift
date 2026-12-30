import SwiftUI
import LexiFlowCore

struct OnboardingView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var step = 0
    @State private var showPrivacyDetail = false
    @State private var triedLookup = false

    private let totalSteps = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top Progress Dots
            HStack(spacing: LFSpacing.sm) {
                HStack(spacing: 6) {
                    ForEach(0..<totalSteps, id: \.self) { idx in
                        Capsule()
                            .fill(idx == step ? LFColor.accent : LFColor.fill)
                            .frame(width: idx == step ? 22 : 6, height: 6)
                            .animation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion), value: step)
                    }
                }
                Spacer()
                Text("第 \(step + 1) / \(totalSteps) 步")
                    .font(LFFont.caption(scale: scale, weight: .medium).monospacedDigit())
                    .foregroundStyle(LFColor.textTertiary)
            }
            .padding(.horizontal, LFSpacing.xxxl)
            .padding(.top, LFSpacing.xxl)

            // Step Body
            Group {
                switch step {
                case 0: welcomeStep
                case 1: accessibilityStep
                default: tryItStep
                }
            }
            .padding(.horizontal, LFSpacing.xxxl)
            .padding(.vertical, LFSpacing.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider().overlay(LFColor.borderSubtle)

            // Bottom Action Bar
            HStack {
                if step > 0 {
                    Button("上一步") {
                        withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                            step -= 1
                        }
                    }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .regular))
                } else {
                    Button("跳过引导") {
                        appModel.completeOnboarding()
                    }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .regular))
                }

                Spacer()

                if step < totalSteps - 1 {
                    Button("继续") {
                        withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                            step += 1
                        }
                    }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
                } else {
                    Button("开始使用 LexiFlow") {
                        appModel.completeOnboarding()
                    }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
                }
            }
            .padding(.horizontal, LFSpacing.xxxl)
            .frame(height: 56)
            .background(LFColor.surface)
        }
        .frame(width: 600, height: 460)
        .background(LFColor.bgWindow)
        .onAppear {
            appModel.refreshAccessibilityStatus()
            Task { await appModel.refreshTranslationAvailability() }
        }
        .task(id: appModel.settingsAccessibilityTrusted) {
            guard !appModel.settingsAccessibilityTrusted else { return }
            while !Task.isCancelled && !appModel.settingsAccessibilityTrusted {
                try? await Task.sleep(for: .seconds(2))
                if Task.isCancelled { break }
                appModel.refreshAccessibilityStatus()
            }
        }
    }

    // MARK: - Step 1: Welcome & Learning Loop

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: LFSpacing.xl) {
            HStack(spacing: LFSpacing.lg) {
                ZStack {
                    RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous)
                        .fill(LFColor.brandGradient)
                        .frame(width: 60, height: 60)
                    Image(systemName: "character.book.closed.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(LFColor.textOnAccent)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("欢迎使用 LexiFlow")
                        .font(LFFont.title1(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                    Text("安静、离线、专注的 macOS 语言学习工作台")
                        .font(LFFont.callout(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
            }

            // 5-Step Loop Diagram
            HStack(spacing: 6) {
                loopStep("翻译", icon: "character.book.closed")
                loopArrow
                loopStep("理解", icon: "puzzlepiece.extension")
                loopArrow
                loopStep("收藏", icon: "star.fill")
                loopArrow
                loopStep("复习", icon: "graduationcap.fill")
                loopArrow
                loopStep("掌握", icon: "checkmark.seal.fill")
            }
            .padding(LFSpacing.lg)
            .frame(maxWidth: .infinity)
            .background(LFColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous)
                    .stroke(LFColor.borderSubtle, lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: LFSpacing.sm) {
                featureLine(icon: "book.closed.fill", tint: LFColor.accent, text: "内置 44,000+ 离线词条、107,000+ 双语例句与 33,000+ 历史词源")
                featureLine(icon: "waveform", tint: LFColor.posVerb, text: "设备端翻译与本地 Kokoro 神经语音，核心功能无需网络")
                featureLine(icon: "lock.shield.fill", tint: LFColor.success, text: "无账号、无遥测、无广告；你的词汇与学习记录只保存在本机")
            }
        }
    }

    private func loopStep(_ title: String, icon: String) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(LFColor.accentSoft)
                    .frame(width: 36, height: 36)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(LFColor.accent)
            }
            Text(title)
                .font(LFFont.footnote(scale: scale, weight: .semibold))
                .foregroundStyle(LFColor.textPrimary)
        }
        .frame(maxWidth: .infinity)
    }

    private var loopArrow: some View {
        Image(systemName: "arrow.right")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(LFColor.textTertiary)
            .padding(.bottom, 18)
    }

    private func featureLine(icon: String, tint: Color, text: String) -> some View {
        HStack(spacing: LFSpacing.md) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(tint)
                .frame(width: 20)
            Text(text)
                .font(LFFont.callout(scale: scale))
                .foregroundStyle(LFColor.textSecondary)
        }
    }

    // MARK: - Step 2: Accessibility Permission

    private var accessibilityStep: some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            VStack(alignment: .leading, spacing: LFSpacing.sm) {
                Text("开启跨应用划词取词")
                    .font(LFFont.title1(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                Text("在 Safari、PDF 或任意应用中选中文字按 ⌥D，即可原地查词并自动带入原句语境。")
                    .font(LFFont.callout(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                    .lfBodyLineSpacing()
            }

            HStack(spacing: LFSpacing.md) {
                Image(systemName: appModel.settingsAccessibilityTrusted ? "checkmark.circle.fill" : "hand.raised.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(appModel.settingsAccessibilityTrusted ? LFColor.success : LFColor.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(appModel.settingsAccessibilityTrusted ? "辅助功能已授权" : "尚未授予辅助功能权限")
                        .font(LFFont.callout(scale: scale, weight: .semibold))
                        .foregroundStyle(LFColor.textPrimary)
                    Text(appModel.settingsAccessibilityTrusted ? "已就绪！随时可按 ⌥D 划词翻译。" : "授权后自动检测生效；跳过也可使用剪贴板翻译（⌥V）与翻译中心。")
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
                Spacer()
                if !appModel.settingsAccessibilityTrusted {
                    Button("请求授权") {
                        appModel.requestAccessibilityPermission()
                    }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .small))
                }
            }
            .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e0)

            Button {
                withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                    showPrivacyDetail.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Text("了解更多隐私保护机制")
                    Image(systemName: showPrivacyDetail ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                }
                .font(LFFont.footnote(scale: scale, weight: .medium))
                .foregroundStyle(LFColor.accent)
            }
            .buttonStyle(.plain)

            if showPrivacyDetail {
                Text("LexiFlow 不在后台监听键盘或鼠标，仅在你主动触发 ⌥D 时读取一次选区；密码管理器与系统安全输入框始终硬阻止读取。")
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                    .lfBodyLineSpacing()
                    .transition(.opacity)
            }

            HStack(spacing: LFSpacing.sm) {
                Image(systemName: "globe")
                    .font(.system(size: 12))
                    .foregroundStyle(LFColor.info)
                Text(appModel.translationAvailabilityText)
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textTertiary)
            }
        }
    }

    // MARK: - Step 3: Interactive Try-It

    private var tryItStep: some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            VStack(alignment: .leading, spacing: LFSpacing.sm) {
                Text("试一试查词体验")
                    .font(LFFont.title1(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                Text("点击下面例句中的高亮单词「efficient」，预览划词浮窗卡片效果。")
                    .font(LFFont.callout(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
            }

            // Sample Sentence Card
            HStack(spacing: 6) {
                Text("The new offline engine is remarkably")
                    .font(LFFont.bodyLarge(scale: scale, serif: true))
                    .foregroundStyle(LFColor.textPrimary)
                Button {
                    withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                        triedLookup = true
                    }
                    appModel.speech.speak(text: "efficient", language: "en", accent: "us")
                } label: {
                    Text("efficient")
                        .font(LFFont.bodyLarge(scale: scale, serif: true).weight(.semibold))
                        .foregroundStyle(LFColor.accentSoftText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(LFColor.accentSoft)
                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous))
                }
                .buttonStyle(.plain)
                Text("for daily reading.")
                    .font(LFFont.bodyLarge(scale: scale, serif: true))
                    .foregroundStyle(LFColor.textPrimary)
                Spacer()
            }
            .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e0)

            // Simulated Floating Card Feedback
            if triedLookup {
                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    HStack {
                        Text("efficient")
                            .font(LFFont.wordCompact(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                        Text("/ɪˈfɪʃ(ə)nt/")
                            .font(LFFont.footnote(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                        Spacer()
                        LFBadge(style: .custom(text: "Oxford 3000", color: LFColor.info))
                    }
                    HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                        LFBadge(style: .pos("adj."))
                        Text("有效率的；高效的；能干的")
                            .font(LFFont.callout(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.textPrimary)
                    }
                    Text("词根：ef-（出）+ fic（做）+ -ient → 做得出色的 → 高效的")
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
                .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e2)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
            } else {
                HStack(spacing: LFSpacing.sm) {
                    Image(systemName: "cursorarrow.click")
                        .foregroundStyle(LFColor.accent)
                    Text("点击上方蓝底单词「efficient」体验即时发声与释义卡片")
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textTertiary)
                }
            }
        }
    }
}
