import SwiftUI
import AppKit
import LexiFlowCore

/// 翻译页单词详解：音标发音（美/英）、收藏、词根词缀、例句、语法用法与单词微课入口。
struct WordStudyPanel: View {
    @EnvironmentObject var appModel: AppModel
    let entry: WordEntry
    @State private var selectedExampleCategory = "全部"
    @State private var showAllExamples = false
    @State private var expandedExampleID: String?
    @State private var selectedExamplePOS = "全部"
    @State private var exampleTranslations: [String: String] = [:]
    @State private var translatingExampleIDs = Set<String>()

    private var groups: [DefinitionGroup] {
        DictionaryDefinitionFormatter.parseChinese(entry.definitionZH ?? "")
    }

    private var englishGroups: [DefinitionGroup] {
        DictionaryDefinitionFormatter.parseEnglish(entry.definitionEN ?? "")
    }

    private var allExamples: [WordExample] {
        entry.examples + appModel.translateUserExamples
    }

    private var roots: [RootAffix] {
        var result = entry.dictionaryRoots
        for item in WordRootAnalyzer.analyze(word: entry.word) {
            if item.kind == .note, !result.isEmpty { continue }
            if !result.contains(where: { $0.kind == item.kind && $0.text.lowercased() == item.text.lowercased() }) {
                result.append(item)
            }
        }
        return result
    }

    private var grammarNotes: [GrammarNote] {
        GrammarAdvisor.notes(for: entry)
    }

    private var aiContext: String {
        var parts: [String] = []
        if let zh = entry.definitionZH, !zh.isEmpty { parts.append("词典释义：\(zh)") }
        if let en = entry.definitionEN, !en.isEmpty { parts.append("英文释义：\(String(en.prefix(400)))") }
        if !roots.isEmpty {
            parts.append("词根词缀：" + roots.map { "\($0.kind.label) \($0.text)（\($0.meaning)）" }.joined(separator: "；"))
        }
        if !synonyms.isEmpty { parts.append("近义词：\(synonyms.prefix(6).joined(separator: ", "))") }
        if !antonyms.isEmpty { parts.append("反义词：\(antonyms.prefix(6).joined(separator: ", "))") }
        if !entry.collocations.isEmpty { parts.append("常见搭配：\(entry.collocations.prefix(5).joined(separator: ", "))") }
        let examples = entry.examples.prefix(3).map { ex in
            ex.zh.isEmpty ? ex.en : "\(ex.en)（\(ex.zh)）"
        }
        if !examples.isEmpty { parts.append("例句：" + examples.joined(separator: " | ")) }
        if let etymology = entry.etymology, !etymology.isEmpty {
            parts.append("词源：\(String(etymology.prefix(300)))")
        }
        return parts.joined(separator: "\n")
    }

    private var isCollected: Bool {
        appModel.translateCollected || (appModel.translateLookupInfo?.existsInVocab ?? false)
    }

    private var lookupCount: Int {
        max(appModel.translateLookupInfo?.lookupCount ?? 0, 1)
    }

    private var synonyms: [String] {
        entry.relations.filter { $0.type == .synonym }.map(\.word)
    }

    private var antonyms: [String] {
        entry.relations.filter { $0.type == .antonym }.map(\.word)
    }

    private var formItems: [(label: String, value: String)] {
        let labels: [String: String] = [
            "p": "过去式", "d": "过去分词", "i": "现在分词", "3": "第三人称单数",
            "s": "复数", "r": "比较级", "t": "最高级", "0": "原形"
        ]
        return (entry.exchangeRaw ?? "")
            .split(separator: "/")
            .compactMap { part -> (String, String)? in
                let pieces = part.split(separator: ":", maxSplits: 1).map(String.init)
                guard pieces.count == 2, let label = labels[pieces[0]], !pieces[1].isEmpty else { return nil }
                return (label, pieces[1])
            }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerCard
            definitionsCard
            if !entry.collocations.isEmpty { collocationsCard }
            rootsCard
        etymologyMemoryCard
            if !synonyms.isEmpty || !antonyms.isEmpty { relationsCard }
            if !formItems.isEmpty { formsCard }
            examplesCard
            grammarCard
        }
    }

    // MARK: Header

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if let emoji = WordImageProvider.shared.emoji(for: entry.word) {
                    Text(emoji)
                        .font(.system(size: 34))
                        .frame(width: 48, height: 48)
                        .background(Theme.fill)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityLabel("\(entry.word) 配图")
                }
                Text(entry.word)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
                Spacer(minLength: 8)
                SourceBadge(source: entry.source)
            }

            HStack(spacing: 8) {
                pronunciationButton(title: "美式", phonetic: entry.phoneticUS, accent: "us")
                pronunciationButton(title: "英式", phonetic: entry.phoneticUK ?? entry.phoneticUS, accent: "uk")
                Spacer(minLength: 4)
                Button {
                    Task { await appModel.collectTranslateEntry() }
                } label: {
                    Label(isCollected ? "已收藏" : "收藏", systemImage: isCollected ? "star.fill" : "star")
                }
                .buttonStyle(isCollected ? AnyButtonStyle(SecondaryButtonStyle()) : AnyButtonStyle(PrimaryButtonStyle()))
                .disabled(isCollected)
                .accessibilityLabel(isCollected ? "已收藏到生词本" : "收藏到生词本")
            }

            if let phoneticSource = entry.phoneticSource, !phoneticSource.isEmpty {
                Text(phoneticSource)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
            }

            HStack(spacing: 8) {
                Button {
                    appModel.openLessonPlayer()
                } label: {
                    Label("单词微课视频", systemImage: "play.rectangle.fill")
                }
                .buttonStyle(SecondaryButtonStyle())

                Button {
                    openVideoSearch()
                } label: {
                    Label("搜索讲解视频", systemImage: "safari")
                }
                .buttonStyle(GhostButtonStyle())

                Button {
                    appModel.presentAIAssistant(task: .wordExplanation, input: entry.word, context: aiContext)
                } label: {
                    Label("AI 讲解", systemImage: "sparkles")
                }
                .buttonStyle(SecondaryButtonStyle())

                Spacer(minLength: 0)

                Text(isCollected ? "已查询 \(lookupCount) 次 · 学习中" : "已查询 \(lookupCount) 次")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
            }

            if !tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(tags, id: \.self) { tag in
                            MetaChip(text: tag)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(Theme.content)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
    }

    private func pronunciationButton(title: String, phonetic: String?, accent: String) -> some View {
        Button {
            appModel.speech.speak(text: entry.word, language: "en", accent: accent)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.accent)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                if let phonetic, !phonetic.isEmpty {
                    Text("/\(phonetic)/")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Theme.fill)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)发音 \(entry.word)")
    }

    // MARK: Definitions

    private var definitionsCard: some View {
        studyCard(title: "释义", systemImage: "text.book.closed") {
            if !groups.isEmpty {
                DefinitionListView(groups: groups, maxSensesPerGroup: 6)
            } else if let en = entry.definitionEN, !en.isEmpty {
                Text(en)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            } else {
                Text("暂无本地释义")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textTertiary)
            }
            if let en = entry.definitionEN, !en.isEmpty, !englishGroups.isEmpty {
                Divider().overlay(Theme.separator)
                VStack(alignment: .leading, spacing: 4) {
                    Text("英文释义")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                    ForEach(englishGroups.prefix(2)) { group in
                        Text(group.senses.joined(separator: "; "))
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    // MARK: Roots & affixes

    private var rootsCard: some View {
        studyCard(title: "词根词缀", systemImage: "puzzlepiece.extension") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(roots) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.kind.label)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(rootColor(item.kind))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(rootColor(item.kind).opacity(0.13))
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        Text(item.text)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.textPrimary)
                        Text(item.meaning)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private func rootColor(_ kind: RootAffix.Kind) -> Color {
        switch kind {
        case .prefix: return Theme.accent
        case .root: return Theme.posColor("v.")
        case .suffix: return Theme.posColor("adj.")
        case .note: return Theme.textSecondary
        }
    }

    // MARK: Collocations / relations / forms

    private var collocationsCard: some View {
        studyCard(title: "常见搭配", systemImage: "link") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(entry.collocations, id: \.self) { phrase in
                    Button {
                        lookupSuggestion(phrase)
                    } label: {
                        Text(phrase)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.fill)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查询搭配 \(phrase)")
                }
            }
        }
    }

    private var relationsCard: some View {
        studyCard(title: "同义词与反义词", systemImage: "arrow.triangle.branch") {
            VStack(alignment: .leading, spacing: 10) {
                if !synonyms.isEmpty {
                    relationRow(title: "近义 / 同义", words: synonyms, tint: Theme.success)
                }
                if !antonyms.isEmpty {
                    relationRow(title: "反义词", words: antonyms, tint: Theme.danger)
                }
            }
        }
    }

    private func relationRow(title: String, words: [String], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
                ForEach(words, id: \.self) { word in
                    let gloss = appModel.translateRelationGlosses[word] ?? appModel.translateRelationGlosses[word.lowercased()] ?? ""
                    Button {
                        lookupSuggestion(word)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(word)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(tint)
                                .fixedSize(horizontal: false, vertical: true)
                                .layoutPriority(1)
                            if !gloss.isEmpty {
                                Text(gloss)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(tint.opacity(0.11))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(gloss.isEmpty ? "查询 \(word)" : "查询 \(word)：\(gloss)")
                }
            }
        }
    }

    private var formsCard: some View {
        studyCard(title: "词形变化", systemImage: "textformat.abc") {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(formItems.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.label)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 92, alignment: .leading)
                        Text(item.value)
                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.textPrimary)
                            .textSelection(.enabled)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private func lookupSuggestion(_ word: String) {
        appModel.lookupRelatedWord(word)
    }

    // MARK: Examples

    // MARK: Etymology & memory

    private var etymologyMemoryCard: some View {
        studyCard(title: "词源与记忆", systemImage: "brain.head.profile") {
            VStack(alignment: .leading, spacing: 10) {
                if let etymology = entry.etymology, !etymology.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("历史词源")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                        Text(etymology)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        if let source = entry.etymologySource, !source.isEmpty {
                            Text("词源来源：\(source)（Wiktionary / Kaikki · CC BY-SA 4.0 / GFDL）")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("构词记忆")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Text(memoryFormula)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                if !allExamples.isEmpty, let example = allExamples.first {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("语境记忆")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                        Text("在句子中回忆：“\(example.en)”")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(example.zh)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("联想提示")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Text(memoryTip)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("词源说明：当前本地词库尚未收录权威词源（Wiktionary 词源将在后续词库更新中导入）；以上构词分析基于现代构词提示，非历史词源结论。")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var memoryFormula: String {
        let meaningful = roots.filter { $0.kind != .note }
        guard !meaningful.isEmpty else { return "\(entry.word) 为整体记忆词，可结合读音与例句记忆。" }
        let parts = meaningful.map { item in
            "\(item.text)（\(item.meaning)）"
        }
        return "\(entry.word) = " + parts.joined(separator: " + ")
    }

    private var memoryTip: String {
        if let firstExample = allExamples.first, !firstExample.en.isEmpty {
            return "把 \(entry.word) 和真实语境绑定：先回忆原句，再回忆词义。复习时尝试用 \(entry.word) 自己造一个句子。"
        }
        if let note = roots.first(where: { $0.kind == .note }) {
            return note.meaning
        }
        return "先掌握核心释义，再把单词放入例句中主动使用，比孤立背诵更牢固。"
    }

    private var exampleCategories: [String] {
        var seen: [String] = []
        for example in allExamples {
            let category = exampleCategoryLabel(example)
            if !seen.contains(category) { seen.append(category) }
        }
        return seen
    }

    private var examplePOSOptions: [String] {
        var seen: [String] = []
        for example in allExamples {
            if let pos = example.pos, !pos.isEmpty, !seen.contains(pos) { seen.append(pos) }
        }
        return seen
    }

    private var filteredExamples: [WordExample] {
        var list = allExamples
        if selectedExampleCategory != "全部" {
            list = list.filter { exampleCategoryLabel($0) == selectedExampleCategory }
        }
        if selectedExamplePOS != "全部" {
            list = list.filter { ($0.pos ?? "") == selectedExamplePOS }
        }
        return list
    }

    private var examplesCard: some View {
        studyCard(title: "例句", systemImage: "quote.bubble") {
            if allExamples.isEmpty {
                Text("当前开放例句源（Tatoeba / Wiktionary）暂未覆盖该词；可先在词典释义、词根词缀与语境中积累。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    if exampleCategories.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                exampleCategoryChip("全部")
                                ForEach(exampleCategories, id: \.self) { category in
                                    exampleCategoryChip(category)
                                }
                            }
                        }
                    }
                    if examplePOSOptions.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(["全部"] + examplePOSOptions, id: \.self) { pos in
                                    Button {
                                        selectedExamplePOS = pos
                                        showAllExamples = false
                                    } label: {
                                        Text(pos == "全部" ? "词性：全部" : pos)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(selectedExamplePOS == pos ? Theme.accent : Theme.textSecondary)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(selectedExamplePOS == pos ? Theme.accentSoft : Theme.fill)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("按词性筛选例句：\(pos)")
                                }
                            }
                        }
                    }
                    let examples = filteredExamples
                    let visible = showAllExamples ? examples : Array(examples.prefix(4))
                    ForEach(visible) { example in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(exampleCategoryLabel(example))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Theme.accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Theme.accentSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                Text(sourceLabel(example.source))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Theme.textTertiary)
                                if example.isAIGenerated {
                                    Text("AI 生成")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Theme.warning)
                                }
                                Spacer(minLength: 0)
                            }
                            highlightedExampleText(example.en, word: entry.word)
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                            if !example.zh.isEmpty {
                                Text(example.zh)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            } else if let translated = exampleTranslations[example.id] {
                                Text("机器翻译：\(translated)")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            } else {
                                Button {
                                    translateExample(example)
                                } label: {
                                    Label(translatingExampleIDs.contains(example.id) ? "翻译中…" : "翻译此句（设备端）", systemImage: "character.book.closed")
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                                .buttonStyle(GhostButtonStyle())
                                .disabled(translatingExampleIDs.contains(example.id))
                                .accessibilityLabel("翻译此例句")
                            }
                            if expandedExampleID == example.id {
                                exampleGrammarView(example)
                            }
                            HStack(spacing: 6) {
                                Button {
                                    appModel.speech.speak(text: example.en, language: "en", accent: "us")
                                } label: {
                                    Label("朗读", systemImage: "speaker.wave.2")
                                }
                                .buttonStyle(GhostButtonStyle())
                                .accessibilityLabel("朗读例句")

                                Button {
                                    Task { await appModel.saveExampleSentence(example) }
                                } label: {
                                    Label("收藏", systemImage: "bookmark")
                                }
                                .buttonStyle(GhostButtonStyle())
                                .accessibilityLabel("收藏例句")

                                Button {
                                    expandedExampleID = (expandedExampleID == example.id) ? nil : example.id
                                } label: {
                                    Label(expandedExampleID == example.id ? "收起语法" : "语法解析", systemImage: "text.alignleft")
                                }
                                .buttonStyle(GhostButtonStyle())
                                .accessibilityLabel("语法解析")
                                Spacer(minLength: 0)
                            }
                        }
                        if example.id != visible.last?.id {
                            Divider().overlay(Theme.separator)
                        }
                    }
                    if examples.count > 4 {
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) { showAllExamples.toggle() }
                        } label: {
                            Text(showAllExamples ? "收起例句" : "展开全部 \(examples.count) 条例句")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                    Text("例句来源：Tatoeba（CC BY 2.0 FR）· Wiktionary / Kaikki（CC BY-SA 4.0 / GFDL）；AI 生成内容会单独标注。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onChange(of: entry.word) { _, _ in
            selectedExampleCategory = "全部"
            showAllExamples = false
            expandedExampleID = nil
        }
    }

    private func translateExample(_ example: WordExample) {
        guard !translatingExampleIDs.contains(example.id) else { return }
        translatingExampleIDs.insert(example.id)
        Task { @MainActor in
            defer { translatingExampleIDs.remove(example.id) }
            if let translated = await appModel.translateExampleText(example.en), !translated.isEmpty {
                exampleTranslations[example.id] = translated
            }
        }
    }

    private func exampleCategoryChip(_ category: String) -> some View {
        Button {
            selectedExampleCategory = category
            showAllExamples = false
        } label: {
            Text(category == "全部" ? "全部 \(allExamples.count)" : category)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(selectedExampleCategory == category ? Theme.accent : Theme.textSecondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(selectedExampleCategory == category ? Theme.accentSoft : Theme.fill)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("筛选例句：\(category)")
    }

    private func exampleCategoryLabel(_ example: WordExample) -> String {
        if let cat = example.category, !cat.isEmpty { return cat }
        return example.source.contains("kaikki") ? "词典例句" : "双语例句"
    }

    private func sourceLabel(_ source: String) -> String {
        if source.contains("kaikki") { return "Wiktionary · Kaikki" }
        if source.contains("tatoeba") { return "Tatoeba" }
        return source
    }

    private func highlightedExampleText(_ sentence: String, word: String) -> Text {
        let ns = sentence as NSString
        let nsLower = sentence.lowercased() as NSString
        let pattern = word.lowercased()
        guard !pattern.isEmpty, ns.length == nsLower.length else { return Text(sentence) }
        var result = Text("")
        var location = 0
        while location < nsLower.length {
            let range = nsLower.range(of: pattern, options: [], range: NSRange(location: location, length: nsLower.length - location))
            if range.location == NSNotFound { break }
            if range.location > location {
                result = result + Text(ns.substring(with: NSRange(location: location, length: range.location - location)))
            }
            result = result + Text(ns.substring(with: range)).foregroundColor(Theme.accent).bold()
            location = range.location + range.length
        }
        if location < ns.length {
            result = result + Text(ns.substring(with: NSRange(location: location, length: ns.length - location)))
        }
        return result
    }

    private func exampleGrammarView(_ example: WordExample) -> some View {
        let analysis = SentenceAnalyzer.analyze(sentence: example.en)
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(analysis.tone) · \(analysis.wordCount) 词 · \(analysis.clauseHint)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            ForEach(analysis.structures.prefix(3)) { note in
                Text("\(note.title)：\(note.detail)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fill)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: Grammar

    private var grammarCard: some View {
        studyCard(title: "语法与用法", systemImage: "text.alignleft") {
            if grammarNotes.isEmpty {
                Text("暂无额外语法说明")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textTertiary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(grammarNotes) { note in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(note.title)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                            Text(note.detail)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        }
    }

    // MARK: Helpers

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

    private var tags: [String] {
        var result: [String] = []
        if entry.oxford3000 { result.append("Oxford 3000") }
        if let collins = entry.collinsLevel, collins > 0 { result.append("Collins \(collins)★") }
        result.append(contentsOf: entry.examTags.map { $0.uppercased() })
        if let bnc = entry.bncRank { result.append("BNC \(bnc)") }
        if let frq = entry.frqRank { result.append("COCA \(frq)") }
        return result
    }

    private func openVideoSearch() {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "search.bilibili.com"
        components.path = "/all"
        components.queryItems = [URLQueryItem(name: "keyword", value: "\(entry.word) 英语 单词 讲解")]
        if let url = components.url {
            NSWorkspace.shared.open(url)
        }
    }
}

/// 类型擦除按钮样式，便于按状态在 Primary / Secondary 间切换。
struct AnyButtonStyle: ButtonStyle {
    private let makeBodyClosure: (Configuration) -> AnyView

    init<S: ButtonStyle>(_ style: S) {
        makeBodyClosure = { configuration in
            AnyView(style.makeBody(configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        makeBodyClosure(configuration)
    }
}
