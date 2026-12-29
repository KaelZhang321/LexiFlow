import SwiftUI
import LexiFlowCore

/// 拼写 / 听写模式的输入与校验组件；正确后回调 `onCorrect` 直接揭示答案。
struct TypedRecallInput: View {
    let card: DueCard
    let mode: ReviewMode
    var onSpeak: () -> Void = {}
    let onCorrect: () -> Void

    @State private var answer = ""
    @State private var feedback: String?
    @State private var isError = false
    @FocusState private var focused: Bool

    private var isListening: Bool { mode == .listening }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isListening {
                HStack(spacing: 8) {
                    Button(action: onSpeak) {
                        Label("播放发音", systemImage: "speaker.wave.2.fill")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    Text("听发音，输入你听到的单词（可重复播放）")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                }
            } else {
                Text(card.definitionPreview?.isEmpty == false ? (card.definitionPreview ?? "") : "根据释义拼写单词")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let phonetic = card.phonetic, !phonetic.isEmpty {
                    Text("/\(phonetic)/")
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            HStack(spacing: 8) {
                TextField("输入单词", text: $answer)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 17, weight: .medium, design: .monospaced))
                    .focused($focused)
                    .onSubmit { check() }
                    .accessibilityLabel(isListening ? "听写答案输入框" : "拼写答案输入框")
                Button("检查", action: check)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(answer.trimmed.isEmpty)
            }

            if let feedback {
                Text(feedback)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(isError ? Theme.warning : Theme.success)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            focused = true
            if isListening { onSpeak() }
        }
    }

    private func check() {
        let actual = answer.trimmed.normalizedWordKey
        guard !actual.isEmpty else { return }
        let expected = card.word.trimmed.normalizedWordKey
        if actual == expected {
            feedback = "回答正确 ✓"
            isError = false
            onCorrect()
        } else {
            feedback = "拼写还不正确，可以再试一次，或点击“显示答案”。"
            isError = true
        }
    }
}
