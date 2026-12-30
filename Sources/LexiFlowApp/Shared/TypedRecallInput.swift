import SwiftUI
import LexiFlowCore

/// 拼写 / 听写模式输入组件：正确立即翻面；错误轻抖动并逐字母高亮差异。
struct TypedRecallInput: View {
    let card: DueCard
    let mode: ReviewMode
    var onSpeak: () -> Void = {}
    let onCorrect: () -> Void

    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var answer = ""
    @State private var lastAttempt: String?
    @State private var isCorrect = false
    @State private var shakeToken = 0
    @FocusState private var focused: Bool

    private var isListening: Bool { mode == .listening }

    var body: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            if isListening {
                HStack(spacing: LFSpacing.md) {
                    Button(action: onSpeak) {
                        HStack(spacing: 6) {
                            Image(systemName: "speaker.wave.2.fill")
                            Text("重播发音")
                            LFKeycap(text: "⌘R")
                        }
                    }
                    .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                    .keyboardShortcut("r", modifiers: .command)

                    Text("听发音，输入你听到的英文单词")
                        .font(LFFont.callout(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
            } else {
                Text(card.definitionPreview?.isEmpty == false ? (card.definitionPreview ?? "") : "根据释义拼写单词")
                    .font(LFFont.bodyLarge(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                    .lfBodyLineSpacing()
                    .fixedSize(horizontal: false, vertical: true)
                if let phonetic = card.phonetic, !phonetic.isEmpty {
                    Text("/\(phonetic)/")
                        .font(LFFont.phonetic(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
            }

            HStack(spacing: LFSpacing.sm) {
                TextField("输入单词并回车…", text: $answer)
                    .textFieldStyle(.plain)
                    .font(LFFont.mono(scale: scale, size: 17, weight: .medium))
                    .foregroundStyle(LFColor.textPrimary)
                    .padding(.horizontal, LFSpacing.md)
                    .frame(height: 40)
                    .background(LFColor.surfaceSunken)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                            .stroke(
                                isCorrect ? LFColor.success : (lastAttempt != nil ? LFColor.danger : (focused ? LFColor.accent : LFColor.borderDefault)),
                                lineWidth: focused || isCorrect || lastAttempt != nil ? 1.5 : 1
                            )
                    )
                    .offset(x: shakeOffset)
                    .focused($focused)
                    .onSubmit { check() }
                    .accessibilityLabel(isListening ? "听写答案输入框" : "拼写答案输入框")

                Button("检查", action: check)
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .large))
                    .disabled(answer.trimmed.isEmpty)
            }

            if isCorrect {
                Label("拼写完全正确", systemImage: "checkmark.circle.fill")
                    .font(LFFont.callout(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.success)
            } else if let attempt = lastAttempt {
                VStack(alignment: .leading, spacing: 4) {
                    Text("逐字母对比（可修改重试，或按 Space 显示答案）：")
                        .font(LFFont.caption(scale: scale, weight: .regular))
                        .foregroundStyle(LFColor.textTertiary)
                    letterDiffView(attempt: attempt, expected: card.word)
                }
            }
        }
        .onAppear {
            focused = true
            if isListening { onSpeak() }
        }
    }

    private var shakeOffset: CGFloat {
        guard !reduceMotion else { return 0 }
        return shakeToken % 2 == 1 ? -4 : 0
    }

    private func letterDiffView(attempt: String, expected: String) -> some View {
        let aChars = Array(attempt.lowercased())
        let eChars = Array(expected.lowercased())
        let maxLen = max(aChars.count, eChars.count)
        return HStack(spacing: 2) {
            ForEach(0..<maxLen, id: \.self) { idx in
                if idx < aChars.count && idx < eChars.count {
                    let match = aChars[idx] == eChars[idx]
                    Text(String(aChars[idx]))
                        .font(LFFont.mono(scale: scale, size: 15, weight: .semibold))
                        .foregroundStyle(match ? LFColor.success : LFColor.danger)
                        .strikethrough(!match, color: LFColor.danger)
                } else if idx < aChars.count {
                    Text(String(aChars[idx]))
                        .font(LFFont.mono(scale: scale, size: 15, weight: .semibold))
                        .foregroundStyle(LFColor.danger)
                        .strikethrough(true, color: LFColor.danger)
                } else {
                    Text("_")
                        .font(LFFont.mono(scale: scale, size: 15, weight: .semibold))
                        .foregroundStyle(LFColor.textTertiary)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(LFColor.dangerSoft)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
    }

    private func check() {
        let actual = answer.trimmed.normalizedWordKey
        guard !actual.isEmpty else { return }
        let expected = card.word.trimmed.normalizedWordKey
        if actual == expected {
            isCorrect = true
            lastAttempt = nil
            onCorrect()
        } else {
            isCorrect = false
            lastAttempt = answer.trimmed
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
