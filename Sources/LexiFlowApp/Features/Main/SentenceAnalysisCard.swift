import SwiftUI
import LexiFlowCore

/// 句子翻译结果下方的语言理解卡片：语气/结构提示、重点词汇（可点击查词）与语法结构。
struct SentenceAnalysisCard: View {
    let analysis: SentenceAnalysis
    var onSelectKeyword: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerCard
            if !analysis.keywords.isEmpty { keywordsCard }
            if !analysis.structures.isEmpty { structuresCard }
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.accent)
                Text("句子理解")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
                MetaChip(text: analysis.tone)
                MetaChip(text: "\(analysis.wordCount) 词")
            }
            Text(analysis.clauseHint)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("本地规则生成的结构提示，用于辅助理解；不构成权威语法结论。")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.content)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
    }

    private var keywordsCard: some View {
        studyCard(title: "重点词汇", systemImage: "key.horizontal") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(analysis.keywords) { keyword in
                    Button {
                        onSelectKeyword(keyword.word)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(keyword.word)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                            if let meaning = keyword.meaning, !meaning.isEmpty {
                                Text(meaning)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.fill)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查询重点词汇 \(keyword.word)")
                }
            }
        }
    }

    private var structuresCard: some View {
        studyCard(title: "结构与语法", systemImage: "list.bullet.indent") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(analysis.structures) { note in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Theme.accent)
                                .frame(width: 5, height: 5)
                            Text(note.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                        }
                        Text(note.detail)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 11)
                    }
                }
            }
        }
    }

    private func studyCard<Content: View>(title: String, systemImage: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.accent)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 0)
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.content)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
    }
}
