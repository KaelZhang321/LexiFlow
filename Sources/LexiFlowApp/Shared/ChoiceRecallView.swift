import SwiftUI
import LexiFlowCore

/// 选择测试：2×2 卡片（56pt 高），支持键盘 1–4 快捷选择；正确绿色对勾，错误轻抖动并可重试。
struct ChoiceRecallView: View {
    let card: DueCard
    let options: [String]
    var compact: Bool = false
    let onCorrect: () -> Void

    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wrongOptions = Set<String>()
    @State private var correctOption: String?
    @State private var shakeToken = 0

    private var promptText: String {
        let raw = (card.definitionPreview ?? "").trimmed
        guard !raw.isEmpty else { return "请选择与释义对应的英文单词" }
        let groups = DictionaryDefinitionFormatter.parseChinese(raw)
        let senses = groups.flatMap { group in
            group.senses.map { sense in
                if let pos = group.pos, !pos.trimmed.isEmpty { return "\(pos) \(sense)" }
                return sense
            }
        }
        let preview = senses.prefix(3).joined(separator: "；")
        return preview.isEmpty ? raw : preview
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? LFSpacing.md : LFSpacing.lg) {
            VStack(alignment: .leading, spacing: 6) {
                LFOverline(title: "选择对应的英文单词")
                Text(promptText)
                    .font(compact ? LFFont.callout(scale: scale, weight: .medium) : LFFont.bodyLarge(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                    .lfBodyLineSpacing()
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: LFSpacing.sm), GridItem(.flexible(), spacing: LFSpacing.sm)],
                spacing: LFSpacing.sm
            ) {
                ForEach(Array(options.enumerated()), id: \.element) { idx, option in
                    let isWrong = wrongOptions.contains(option)
                    let isRight = correctOption == option
                    Button {
                        choose(option)
                    } label: {
                        HStack(spacing: LFSpacing.sm) {
                            LFKeycap(text: "\(idx + 1)")
                            Text(option)
                                .font(LFFont.body(scale: scale, weight: .medium, serif: true))
                                .foregroundStyle(isRight ? LFColor.success : (isWrong ? LFColor.danger : LFColor.textPrimary))
                                .lineLimit(1)
                            Spacer()
                            if isRight {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(LFColor.success)
                            } else if isWrong {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(LFColor.danger)
                            }
                        }
                        .padding(.horizontal, LFSpacing.md)
                        .frame(height: compact ? 44 : 56)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(isRight ? LFColor.successSoft : (isWrong ? LFColor.dangerSoft : LFColor.fill))
                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.segmentContainer, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: LFRadius.segmentContainer, style: .continuous)
                                .stroke(isRight ? LFColor.success : (isWrong ? LFColor.danger : LFColor.borderSubtle), lineWidth: isRight || isWrong ? 1.5 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(KeyEquivalent(Character(String(idx + 1))), modifiers: [])
                    .accessibilityLabel("选项 \(idx + 1)：\(option)")
                }
            }
            .offset(x: shakeOffset)

            if !wrongOptions.isEmpty && correctOption == nil {
                Text("再想想词形与首字母，按 1–4 继续选择。")
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.danger)
                    .transition(.opacity)
            } else {
                Text("按 1–4 快速选择答案")
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textTertiary)
            }
        }
    }

    private var shakeOffset: CGFloat {
        guard !reduceMotion else { return 0 }
        return shakeToken % 2 == 1 ? -4 : 0
    }

    private func choose(_ option: String) {
        if option.normalizedWordKey == card.word.normalizedWordKey {
            withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                correctOption = option
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(220))
                onCorrect()
            }
        } else {
            _ = withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                wrongOptions.insert(option)
            }
            if !reduceMotion {
                Task { @MainActor in
                    for _ in 0..<4 {
                        withAnimation(.linear(duration: 0.06)) { shakeToken += 1 }
                        try? await Task.sleep(for: .milliseconds(60))
                    }
                }
            }
        }
    }
}
