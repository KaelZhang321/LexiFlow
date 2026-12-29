import SwiftUI
import LexiFlowCore

/// 选择测试：根据中文释义从四个英文单词中选出正确项，答错可重试。
struct ChoiceRecallView: View {
    let card: DueCard
    let options: [String]
    var compact: Bool = false
    let onCorrect: () -> Void

    @State private var wrongOption: String?

    private var promptText: String {
        let raw = (card.definitionPreview ?? "").trimmed
        guard !raw.isEmpty else { return "请选择与释义对应的英文单词" }
        let groups = DictionaryDefinitionFormatter.parseChinese(raw)
        let senses = groups.flatMap { group in
            group.senses.map { sense in
                if let pos = group.pos, !pos.trimmed.isEmpty {
                    return "\(pos) \(sense)"
                }
                return sense
            }
        }
        let preview = senses.prefix(3).joined(separator: "；")
        return preview.isEmpty ? raw : preview
    }

    private var columns: [GridItem] {
        [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("选择对应的英文单词")
                    .font(.system(size: compact ? 11 : 11.5, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                Text(promptText)
                    .font(.system(size: compact ? 12.5 : 14, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(options, id: \.self) { option in
                    Button {
                        choose(option)
                    } label: {
                        Text(option)
                            .font(.system(size: compact ? 13 : 14, weight: .medium))
                            .foregroundStyle(optionColor(option))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, compact ? 8 : 10)
                            .background(optionBackground(option))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(optionBorder(option), lineWidth: 0.8)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("选项 \(option)")
                }
            }

            if let wrongOption {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.counterclockwise.circle")
                        .font(.system(size: 11.5))
                    Text("“\(wrongOption)” 不是正确答案，再想想词形与首字母，可以继续选择。")
                        .font(.system(size: compact ? 11 : 11.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Theme.danger)
                .transition(.opacity)
            } else {
                Text("共 4 个选项 · 选出正确答案后查看释义与语境")
                    .font(.system(size: compact ? 10.5 : 11))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private func choose(_ option: String) {
        if option.normalizedWordKey == card.word.normalizedWordKey {
            wrongOption = nil
            onCorrect()
        } else {
            withAnimation(.easeInOut(duration: 0.15)) {
                wrongOption = option
            }
        }
    }

    private func optionBackground(_ option: String) -> Color {
        if option == wrongOption { return Theme.danger.opacity(0.10) }
        return Theme.fill
    }

    private func optionBorder(_ option: String) -> Color {
        if option == wrongOption { return Theme.danger.opacity(0.45) }
        return Theme.separator
    }

    private func optionColor(_ option: String) -> Color {
        if option == wrongOption { return Theme.danger }
        return Theme.textPrimary
    }
}
