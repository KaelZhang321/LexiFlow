import SwiftUI
import AppKit
import LexiFlowCore

/// 收藏句子管理页（对应 `saved_sentences` 表，支持搜索、点词速查、朗读、复制、AI 解析与撤销删除）。
struct SavedSentencesView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale
    @State private var hoveredID: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LFSpacing.xl) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: LFSpacing.xs) {
                        Text("收藏句子")
                            .font(LFFont.title1(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                        Text("共 \(appModel.savedSentences.count) 句 · 点击句子中的英文单词可弹出迷你词卡")
                            .font(LFFont.footnote(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                    }
                    Spacer()
                    LFSearchField(
                        text: $appModel.savedSentencesSearch,
                        placeholder: "搜索收藏的句子或译文…"
                    )
                    .frame(width: 280)
                }

                if appModel.savedSentences.isEmpty {
                    LFEmptyState(
                        systemImage: "bookmark",
                        title: appModel.savedSentencesSearch.trimmed.isEmpty ? "还没有收藏的句子" : "没有匹配的句子",
                        message: appModel.savedSentencesSearch.trimmed.isEmpty
                            ? "在翻译中心或单词例句中点击「收藏句子」，即可在这里反复精读。"
                            : "换个关键词试试。",
                        actionTitle: appModel.savedSentencesSearch.trimmed.isEmpty ? "前往翻译" : nil,
                        action: appModel.savedSentencesSearch.trimmed.isEmpty ? { appModel.section = .translate } : nil
                    )
                } else {
                    LazyVStack(alignment: .leading, spacing: LFSpacing.md) {
                        ForEach(appModel.savedSentences) { item in
                            sentenceCard(item)
                        }
                    }
                }
            }
            .padding(.horizontal, LFSpacing.xxxl)
            .padding(.vertical, LFSpacing.xxl)
            .frame(maxWidth: LFSpacing.readingMaxWidth + 160, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(LFColor.bgWindow)
        .task(id: appModel.savedSentencesSearch) {
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            await appModel.refreshSavedSentences()
        }
        .onAppear {
            Task { await appModel.refreshSavedSentences() }
        }
    }

    private func sentenceCard(_ item: SavedSentence) -> some View {
        let isHovered = hoveredID == item.id
        return VStack(alignment: .leading, spacing: LFSpacing.sm) {
            HStack(alignment: .top, spacing: LFSpacing.md) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(isHovered ? LFColor.accent : LFColor.borderDefault)
                    .frame(width: 2.5)

                VStack(alignment: .leading, spacing: LFSpacing.xs) {
                    LFInteractiveWordWrap(sentence: item.text, serif: true, fontSize: 15)
                        .environmentObject(appModel)

                    if let trans = item.translation, !trans.isEmpty {
                        Text(trans)
                            .font(LFFont.body(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                            .lfBodyLineSpacing()
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }

                    HStack(spacing: LFSpacing.sm) {
                        if let app = item.sourceApp, !app.isEmpty {
                            MetaChip(text: app)
                        }
                        Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(LFFont.caption(scale: scale, weight: .regular))
                            .foregroundStyle(LFColor.textTertiary)
                        Spacer()

                        HStack(spacing: 2) {
                            LFIconButton(systemImage: "speaker.wave.2", tooltip: "朗读原句", iconSize: 13) {
                                let lang = LanguagePair.detect(for: item.text).source
                                appModel.speech.speak(text: item.text, language: lang, accent: "us")
                            }
                            LFIconButton(systemImage: "doc.on.doc", tooltip: "复制双语", iconSize: 13) {
                                let combined = item.translation.map { "\(item.text)\n\($0)" } ?? item.text
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(combined, forType: .string)
                                appModel.showToast("已复制句子")
                            }
                            LFIconButton(systemImage: "sparkles", tooltip: "AI 语法与语境解析", tint: LFColor.ai, iconSize: 13) {
                                appModel.presentAIAssistant(task: .grammar, input: item.text, context: item.translation ?? "")
                            }
                            LFIconButton(systemImage: "trash", tooltip: "删除句子", tint: LFColor.textTertiary, iconSize: 13) {
                                Task { await appModel.deleteSavedSentenceWithUndo(id: item.id) }
                            }
                        }
                        .opacity(isHovered ? 1 : 0.45)
                    }
                    .padding(.top, LFSpacing.xs)
                }
            }
        }
        .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: isHovered ? .e1 : .e0)
        .onHover { hovering in
            if hovering { hoveredID = item.id }
            else if hoveredID == item.id { hoveredID = nil }
        }
    }
}
