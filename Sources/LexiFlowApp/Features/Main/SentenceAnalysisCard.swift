import SwiftUI
import LexiFlowCore

/// 句子翻译结果下方的语言理解卡片：语气/结构提示、重点词汇（可点击查词）与语法结构。
struct SentenceAnalysisCard: View {
    let analysis: SentenceAnalysis
    var onSelectKeyword: (String) -> Void
    @Environment(\.lfFontScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            VStack(alignment: .leading, spacing: LFSpacing.md) {
                LFSectionHeader(title: "句子理解") {
                    HStack(spacing: 6) {
                        MetaChip(text: analysis.tone)
                        MetaChip(text: "\(analysis.wordCount) 词")
                    }
                }
                Text(analysis.clauseHint)
                    .font(LFFont.body(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                    .lfBodyLineSpacing()
                    .fixedSize(horizontal: false, vertical: true)

                if !analysis.keywords.isEmpty {
                    Divider().overlay(LFColor.borderSubtle)
                    LFOverline(title: "重点词汇", count: analysis.keywords.count)
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 140), spacing: LFSpacing.sm, alignment: .leading)],
                        alignment: .leading,
                        spacing: LFSpacing.sm
                    ) {
                        ForEach(analysis.keywords) { keyword in
                            Button {
                                onSelectKeyword(keyword.word)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(keyword.word)
                                        .font(LFFont.callout(scale: scale, weight: .semibold))
                                        .foregroundStyle(LFColor.accent)
                                    if let meaning = keyword.meaning, !meaning.isEmpty {
                                        Text(meaning)
                                            .font(LFFont.footnote(scale: scale))
                                            .foregroundStyle(LFColor.textSecondary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, LFSpacing.sm)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(LFColor.fill)
                                .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("查询重点词汇「\(keyword.word)」")
                            .accessibilityLabel("查询重点词汇 \(keyword.word)")
                        }
                    }
                }

                if !analysis.structures.isEmpty {
                    Divider().overlay(LFColor.borderSubtle)
                    LFOverline(title: "语法结构")
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        ForEach(Array(analysis.structures.enumerated()), id: \.element.id) { idx, note in
                            HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                                Text("\(idx + 1).")
                                    .font(LFFont.caption(scale: scale, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(LFColor.accent)
                                    .frame(width: 16, alignment: .trailing)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(note.title)
                                        .font(LFFont.callout(scale: scale, weight: .medium))
                                        .foregroundStyle(LFColor.textPrimary)
                                    Text(note.detail)
                                        .font(LFFont.body(scale: scale))
                                        .foregroundStyle(LFColor.textSecondary)
                                        .lfBodyLineSpacing()
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
            }
            .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
        }
    }
}
