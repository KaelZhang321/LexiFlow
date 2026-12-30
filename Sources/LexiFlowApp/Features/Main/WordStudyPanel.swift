import SwiftUI
import AppKit
import LexiFlowCore

/// 单词详解核心面板（翻译中心与词典中心共用）：
/// 顶部永久固定 Tab 锚点栏（滚动不消失）→ 可滚动正文（单词头 + 释义 / 例句 / 词根 / 近反义 / 搭配 / 词形 / 词源 / 语法）。
struct WordStudyPanel<Footer: View>: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let entry: WordEntry
    var relationGlosses: [String: String]? = nil
    /// nil 时回退到翻译页当前词的用户例句；显式传 [] 表示不加载额外例句。
    var userExamples: [WordExample]? = nil
    var onSelectWord: ((String) -> Void)? = nil
    var contentPaddingHorizontal: CGFloat = 0
    var showsHeaderCard: Bool = true
    @ViewBuilder var footer: () -> Footer

    init(entry: WordEntry,
         relationGlosses: [String: String]? = nil,
         userExamples: [WordExample]? = nil,
         onSelectWord: ((String) -> Void)? = nil,
         contentPaddingHorizontal: CGFloat = 0,
         showsHeaderCard: Bool = true,
         @ViewBuilder footer: @escaping () -> Footer) {
        self.entry = entry
        self.relationGlosses = relationGlosses
        self.userExamples = userExamples
        self.onSelectWord = onSelectWord
        self.contentPaddingHorizontal = contentPaddingHorizontal
        self.showsHeaderCard = showsHeaderCard
        self.footer = footer
    }

    @AppStorage("lexiflow.expandEnglishDefs") private var showEnglishDefs = false
    @State private var selectedSection: StudySection = .definitions
    @State private var selectedExampleCategory = "全部"
    @State private var selectedExamplePOS = "全部"
    @State private var showAllExamples = false
    @State private var expandedExampleID: String?
    @State private var hoveredExampleID: String?
    @State private var exampleTranslations: [String: String] = [:]
    @State private var translatingExampleIDs = Set<String>()
    @State private var showGrammarCard = false
    @State private var speakingAccent: String?
    @State private var localCollected: Bool?
    @State private var selectedCollocationSlot = "全部"
    @State private var showAllCollocations = false
    @Namespace private var anchorNamespace

    enum StudySection: String, CaseIterable, Identifiable {
        case definitions, collocations, examples, roots, relations, forms, etymology, grammar

        var id: String { rawValue }
        var title: String {
            switch self {
            case .definitions: return "释义"
            case .examples: return "例句"
            case .roots: return "词根"
            case .relations: return "近反义"
            case .collocations: return "搭配"
            case .forms: return "词形"
            case .etymology: return "词源"
            case .grammar: return "语法"
            }
        }
    }

    private var glossesMap: [String: String] {
        relationGlosses ?? appModel.translateRelationGlosses
    }

    private var groups: [DefinitionGroup] {
        DictionaryDefinitionFormatter.parseChinese(entry.definitionZH ?? "")
    }

    private var englishGroups: [DefinitionGroup] {
        DictionaryDefinitionFormatter.parseEnglish(entry.definitionEN ?? "")
    }

    private var isEnglishEntry: Bool { entry.language == "en" }

    private var aggregated: AggregatedWordDetail? {
        guard let detail = appModel.aggregatedWord,
              detail.word.normalizedWordKey == entry.normalizedWord else {
            return nil
        }
        return detail
    }

    private var allExamples: [WordExample] {
        // 4. 例句优先展示有道，其次其他在线源，最后本地 Tatoeba/Wiktionary 与用户例句
        let onlineEx: [WordExample] = (aggregated?.examples ?? [])
            .sorted { ($0.source == "有道" ? 0 : 1) < ($1.source == "有道" ? 0 : 1) }
            .map { item in
                WordExample(en: item.en, zh: item.zh, source: item.source, category: item.source == "有道" ? "有道双语例句" : "\(item.source) 例句")
            }
        let extra = userExamples ?? appModel.translateUserExamples
        return onlineEx + entry.examples + extra
    }

    private var roots: [RootAffix] {
        LFRootFormula.merged(dictionaryRoots: entry.dictionaryRoots, word: entry.word)
    }

    private var grammarNotes: [GrammarNote] {
        GrammarAdvisor.notes(for: entry)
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

    private var isCollected: Bool {
        if let localCollected { return localCollected }
        if appModel.translateEntry?.normalizedWord == entry.normalizedWord {
            return appModel.translateCollected || (appModel.translateLookupInfo?.existsInVocab ?? false)
        }
        return appModel.vocab.contains(where: { $0.normalizedLemma == entry.normalizedWord })
    }

    private var lookupCount: Int {
        if appModel.translateEntry?.normalizedWord == entry.normalizedWord {
            return max(appModel.translateLookupInfo?.lookupCount ?? 0, 1)
        }
        return appModel.vocab.first(where: { $0.normalizedLemma == entry.normalizedWord })?.lookupCount ?? 0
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

    private func hasData(for section: StudySection) -> Bool {
        switch section {
        case .definitions: return !groups.isEmpty || !(entry.definitionEN ?? "").isEmpty
        case .examples: return !allExamples.isEmpty
        case .roots: return !roots.isEmpty
        case .relations: return !entry.relations.isEmpty
        case .collocations: return isEnglishEntry || !entry.collocationItems.isEmpty || !entry.collocations.isEmpty
        case .forms: return !formItems.isEmpty
        case .etymology: return isEnglishEntry || !(entry.etymology ?? "").isEmpty
        case .grammar: return !grammarNotes.isEmpty
        }
    }

    private func countBadge(for section: StudySection) -> Int? {
        switch section {
        case .examples: return allExamples.isEmpty ? nil : allExamples.count
        case .relations:
            return entry.relations.isEmpty ? nil : entry.relations.count
        case .collocations:
            let total = entry.collocationItems.isEmpty ? entry.collocations.count : entry.collocationItems.count
            return total > 0 ? total : nil
        case .grammar: return grammarNotes.isEmpty ? nil : grammarNotes.count
        default: return nil
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                // 顶部永久固定 Tab 栏：无论点击哪个 Tab 或向下滚动多久，Tab 始终保持在最上方
                anchorBar(proxy: proxy)
                    .frame(maxWidth: LFSpacing.readingMaxWidth + 120, alignment: .leading)
                    .padding(.horizontal, contentPaddingHorizontal)
                    .padding(.top, LFSpacing.xs)
                    .padding(.bottom, LFSpacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LFColor.bgWindow)
                    .zIndex(2)

                Divider()
                    .overlay(LFColor.borderSubtle)

                ScrollView {
                    VStack(alignment: .leading, spacing: LFSpacing.lg) {
                        if showsHeaderCard {
                            headerCard
                                .id("wordStudyTop")
                        } else {
                            Color.clear
                                .frame(height: 0)
                                .id("wordStudyTop")
                        }

                        // 1. 释义
                        definitionsCard
                            .id(StudySection.definitions)

                        // 2. 高频词语搭配（首屏可见）
                        if hasData(for: .collocations) {
                            collocationsCard
                                .id(StudySection.collocations)
                        }

                        // 3. 例句
                        if hasData(for: .examples) {
                            examplesCard
                                .id(StudySection.examples)
                        }

                        // 4 & 5. 词根词缀 & 近义词/反义词
                        if hasData(for: .roots) {
                            rootsCard
                                .id(StudySection.roots)
                        }

                        if hasData(for: .relations) {
                            relationsCard
                                .id(StudySection.relations)
                        }

                        // 6. 词形变化
                        if hasData(for: .forms) {
                            formsCard
                                .id(StudySection.forms)
                        }

                        // 7. 历史词源与记忆
                        if hasData(for: .etymology) {
                            etymologyMemoryCard
                                .id(StudySection.etymology)
                        }

                        // 8. 语法用法（默认折叠）
                        if hasData(for: .grammar) {
                            grammarCard
                                .id(StudySection.grammar)
                        }

                        footer()
                    }
                    .frame(maxWidth: LFSpacing.readingMaxWidth + 120, alignment: .leading)
                    .padding(.horizontal, contentPaddingHorizontal)
                    .padding(.top, LFSpacing.md)
                    .padding(.bottom, LFSpacing.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .onChange(of: entry.word) { _, _ in
                selectedSection = .definitions
                selectedExampleCategory = "全部"
                selectedExamplePOS = "全部"
                showAllExamples = false
                expandedExampleID = nil
                localCollected = nil
                proxy.scrollTo("wordStudyTop", anchor: .top)
            }
        }
    }

    // MARK: - Header Card

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            HStack(alignment: .top, spacing: LFSpacing.md) {
                if let emoji = WordImageProvider.shared.emoji(for: entry.word) {
                    Text(emoji)
                        .font(.system(size: 28))
                        .frame(width: 48, height: 48)
                        .background(LFColor.fill)
                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous))
                        .accessibilityLabel("\(entry.word) 配图")
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                        Text(entry.word)
                            .font(LFFont.wordHero(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .textSelection(.enabled)
                        Spacer(minLength: LFSpacing.sm)
                        collectControl
                        moreMenu
                    }

                    // 音标 + 美/英发音 + 微课入口
                    HStack(spacing: LFSpacing.sm) {
                        if let phonetic = entry.phoneticUS ?? entry.phoneticUK, !phonetic.isEmpty {
                            Text("/\(phonetic)/")
                                .font(LFFont.phonetic(scale: scale))
                                .foregroundStyle(LFColor.textSecondary)
                                .textSelection(.enabled)
                        }
                        if isEnglishEntry {
                            pronunciationChip(label: "US", accent: "us")
                            pronunciationChip(label: "UK", accent: "uk")
                        } else {
                            Button {
                                appModel.speech.speak(text: entry.word, language: "zh-CN", accent: "us")
                            } label: {
                                Label("朗读", systemImage: "speaker.wave.2.fill")
                            }
                            .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                            .help("朗读中文词条")
                        }

                        Spacer(minLength: 4)

                        if isEnglishEntry {
                            Button {
                                appModel.openLessonPlayer()
                            } label: {
                                Label("微课", systemImage: "play.fill")
                            }
                            .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                            .help("播放五幕离线单词微课")
                        }

                        Button {
                            appModel.presentAIAssistant(
                                task: isEnglishEntry ? .wordExplanation : .explainContext,
                                input: entry.word,
                                context: aiContext
                            )
                        } label: {
                            Label("AI 讲解", systemImage: "sparkles")
                        }
                        .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                        .help("在右侧打开 AI 讲解")
                    }
                }
                if isEnglishEntry {
                    WordVisualCardView(
                        entry: entry,
                        roots: roots,
                        emojiGlyph: WordImageProvider.shared.emoji(for: entry.word)
                    )
                }
            }

            // 考纲 & 词频标签 / 来源
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(examTagItems, id: \.self) { tag in
                        MetaChip(text: tag, tint: LFColor.info, softBackground: LFColor.infoSoft)
                    }
                    ForEach(freqTagItems, id: \.self) { tag in
                        MetaChip(text: tag, tint: LFColor.textSecondary)
                    }
                    SourceBadge(source: entry.source)
                }
            }

            // 已收藏学习状态行
            if isCollected {
                HStack(spacing: LFSpacing.sm) {
                    Circle().fill(LFColor.accent).frame(width: 6, height: 6)
                    Text("已加入生词本\(lookupCount > 0 ? " · 查过 \(lookupCount) 次" : "")")
                        .font(LFFont.footnote(scale: scale, weight: .medium))
                        .foregroundStyle(LFColor.accentSoftText)
                    if let vocabItem = appModel.vocab.first(where: { $0.normalizedLemma == entry.normalizedWord }),
                       let meta = appModel.vocabCardMeta[vocabItem.id],
                       let dueAt = meta.dueAt {
                        Text("· 下次复习：\(dueLabel(dueAt))")
                            .font(LFFont.footnote(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                    }
                    Spacer()
                }
            }
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    @ViewBuilder
    private var collectControl: some View {
        if isCollected {
            Menu {
                Button {
                    Task {
                        await appModel.quickCollectWord(entry: entry, context: nil)
                        localCollected = true
                    }
                } label: {
                    Label("再存一个语境", systemImage: "plus.bubble")
                }
                Button {
                    if let match = appModel.vocab.first(where: { $0.normalizedLemma == entry.normalizedWord }) {
                        appModel.selectVocab(match.id)
                    }
                    appModel.section = .vocabulary
                } label: {
                    Label("在生词本查看", systemImage: "star")
                }
                Divider()
                Button(role: .destructive) {
                    Task {
                        await appModel.removeTranslateEntryFromVocab()
                        localCollected = false
                    }
                } label: {
                    Label("移出生词本", systemImage: "trash")
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "star.fill")
                        .foregroundStyle(LFColor.accent)
                    Text("已收藏")
                        .font(LFFont.callout(scale: scale, weight: .medium))
                        .foregroundStyle(LFColor.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(LFColor.textTertiary)
                }
                .padding(.horizontal, LFSpacing.md)
                .frame(height: LFSpacing.controlRegular)
                .background(LFColor.accentSoft)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                        .stroke(LFColor.accentBorder, lineWidth: 1)
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        } else {
            Button {
                Task {
                    if appModel.translateEntry?.normalizedWord == entry.normalizedWord {
                        await appModel.collectTranslateEntry()
                    } else {
                        await appModel.quickCollectWord(entry: entry, context: nil)
                    }
                    localCollected = true
                }
            } label: {
                Label("收藏", systemImage: "star")
            }
            .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
            .keyboardShortcut("s", modifiers: .command)
            .help("收藏到生词本 ⌘S")
        }
    }

    private var moreMenu: some View {
        Menu {
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.word, forType: .string)
                appModel.showToast("已复制单词")
            } label: {
                Label("复制单词", systemImage: "doc.on.doc")
            }
            Button {
                let text = "\(entry.word)\n\(entry.definitionZH ?? entry.definitionEN ?? "")"
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                appModel.showToast("已复制释义")
            } label: {
                Label("复制释义", systemImage: "text.quote")
            }
            Button {
                appModel.presentAIAssistant(
                    task: isEnglishEntry ? .wordExplanation : .explainContext,
                    input: entry.word,
                    context: aiContext
                )
            } label: {
                Label("AI 深度讲解", systemImage: "sparkles")
            }
            Divider()
            Button {
                openVideoSearch()
            } label: {
                Label("搜索外部讲解视频", systemImage: "safari")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(LFColor.textSecondary)
                .frame(width: 28, height: 28)
                .background(LFColor.fill)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("更多操作")
    }

    private func pronunciationChip(label: String, accent: String) -> some View {
        let isSpeaking = speakingAccent == accent
        return Button {
            speakingAccent = accent
            appModel.speech.speak(text: entry.word, language: isEnglishEntry ? "en" : "zh-CN", accent: accent)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(900))
                if speakingAccent == accent { speakingAccent = nil }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(LFColor.accent)
                    .symbolEffect(.variableColor, isActive: isSpeaking && !reduceMotion)
                Text(label)
                    .font(LFFont.footnote(scale: scale, weight: .medium))
                    .foregroundStyle(isSpeaking ? LFColor.accentSoftText : LFColor.textPrimary)
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(isSpeaking ? LFColor.accentSoft : LFColor.fill)
            .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(accent == "us" ? "美式发音 ⌘E" : "英式发音 ⌘⇧E")
        .accessibilityLabel("\(label == "US" ? "美式" : "英式")发音 \(entry.word)")
    }

    // MARK: - Sticky Anchor Bar (40pt)

    private func anchorBar(proxy: ScrollViewProxy) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: LFSpacing.xs) {
                ForEach(StudySection.allCases) { sec in
                    let available = hasData(for: sec)
                    let active = selectedSection == sec && available
                    Button {
                        guard available else { return }
                        if sec == .grammar { showGrammarCard = true }
                        withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                            selectedSection = sec
                            if sec == .definitions {
                                proxy.scrollTo("wordStudyTop", anchor: .top)
                            } else {
                                proxy.scrollTo(sec, anchor: .top)
                            }
                        }
                    } label: {
                        VStack(spacing: 6) {
                            HStack(spacing: 4) {
                                Text(sec.title)
                                    .font(LFFont.callout(scale: scale, weight: active ? .semibold : .regular))
                                    .foregroundStyle(active ? LFColor.accent : (available ? LFColor.textSecondary : LFColor.textDisabled))
                                if let count = countBadge(for: sec) {
                                    Text("\(count)")
                                        .font(LFFont.caption(scale: scale, weight: .regular).monospacedDigit())
                                        .foregroundStyle(active ? LFColor.accent : LFColor.textTertiary)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.top, 8)

                            if active {
                                RoundedRectangle(cornerRadius: 1, style: .continuous)
                                    .fill(LFColor.accent)
                                    .frame(height: 2)
                                    .matchedGeometryEffect(id: "wordAnchor", in: anchorNamespace)
                            } else {
                                Color.clear.frame(height: 2)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!available)
                }
            }
            .padding(.horizontal, LFSpacing.sm)
        }
        .frame(height: 40)
        .background(LFColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                .stroke(LFColor.borderSubtle, lineWidth: 1)
        )
    }

    // MARK: - 1. Definitions Card

    private var definitionsCard: some View {
        let youdaoZH = (aggregated?.zhDefinitions ?? []).filter { $0.source == "有道" }
        let freeDictEN = (aggregated?.enDefinitions ?? []).filter { $0.source == "FreeDict" }
        let zhSourceLabel = !youdaoZH.isEmpty ? "有道词典" : (entry.source.name.isEmpty ? "ECDICT 本地词典" : entry.source.name)
        let enSourceLabel = !freeDictEN.isEmpty ? "FreeDict" : "本地英文释义"

        return VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSectionHeader(title: "释义") {
                HStack(spacing: LFSpacing.xs) {
                    sourceTag(zhSourceLabel, accent: !youdaoZH.isEmpty)
                    if let src = entry.phoneticSource, !src.isEmpty {
                        Text(src)
                            .font(LFFont.caption(scale: scale, weight: .regular))
                            .foregroundStyle(LFColor.textTertiary)
                    }
                }
            }

            // 1. 中文释义优先采用有道；无数据或断网则兜底本地 ECDICT
            if !youdaoZH.isEmpty {
                VStack(alignment: .leading, spacing: LFSpacing.xs) {
                    ForEach(Array(youdaoZH.enumerated()), id: \.offset) { _, item in
                        Text(item.pos.isEmpty ? item.text : "\(item.pos) \(item.text)")
                            .font(LFFont.body(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                            .lfBodyLineSpacing()
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            } else if !groups.isEmpty {
                DefinitionListView(groups: groups, maxSensesPerGroup: 8)
            } else if let en = entry.definitionEN, !en.isEmpty {
                Text(en)
                    .font(LFFont.body(scale: scale, serif: true))
                    .foregroundStyle(LFColor.textPrimary)
                    .lfBodyLineSpacing()
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            } else {
                Text("暂无本地释义")
                    .font(LFFont.callout(scale: scale))
                    .foregroundStyle(LFColor.textTertiary)
            }

            // 2. 英文释义优先采用 FreeDict；无数据或断网则兜底本地英文释义
            if isEnglishEntry && (!freeDictEN.isEmpty || !englishGroups.isEmpty) {
                Divider().overlay(LFColor.borderSubtle)
                HStack {
                    Button {
                        withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                            showEnglishDefs.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .rotationEffect(.degrees(showEnglishDefs ? 90 : 0))
                            LFOverline(title: "英文释义", count: freeDictEN.isEmpty ? englishGroups.count : freeDictEN.count)
                        }
                        .foregroundStyle(LFColor.textTertiary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    sourceTag(enSourceLabel, accent: !freeDictEN.isEmpty)
                }

                if showEnglishDefs {
                    if !freeDictEN.isEmpty {
                        VStack(alignment: .leading, spacing: LFSpacing.xs) {
                            ForEach(Array(freeDictEN.enumerated()), id: \.offset) { idx, item in
                                Text("\(idx + 1). \(item.pos.isEmpty ? item.text : "[\(item.pos)] \(item.text)")")
                                    .font(LFFont.callout(scale: scale))
                                    .foregroundStyle(LFColor.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                        .transition(.opacity)
                    } else {
                        DefinitionListView(groups: Array(englishGroups.prefix(4)), compact: false, maxSensesPerGroup: 4, serif: true)
                            .transition(.opacity)
                    }
                }
            }
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    // MARK: - 2. Examples Card

    private var exampleCategories: [String] {
        var seen: [String] = []
        for ex in allExamples {
            let cat = exampleCategoryLabel(ex)
            if !seen.contains(cat) { seen.append(cat) }
        }
        return seen
    }

    private var examplePOSOptions: [String] {
        var seen: [String] = []
        for ex in allExamples {
            if let pos = ex.pos, !pos.isEmpty, !seen.contains(pos) { seen.append(pos) }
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
        let examples = filteredExamples
        let visible = showAllExamples ? examples : Array(examples.prefix(3))
        return VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSectionHeader(title: "例句", count: examples.count) {
                if exampleCategories.count > 1 || examplePOSOptions.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if exampleCategories.count > 1 {
                                filterPill("全部", active: selectedExampleCategory == "全部") {
                                    selectedExampleCategory = "全部"
                                    showAllExamples = false
                                }
                                ForEach(exampleCategories, id: \.self) { cat in
                                    filterPill(cat, active: selectedExampleCategory == cat) {
                                        selectedExampleCategory = cat
                                        showAllExamples = false
                                    }
                                }
                            }
                            if examplePOSOptions.count > 1 {
                                ForEach(examplePOSOptions, id: \.self) { pos in
                                    filterPill(pos, active: selectedExamplePOS == pos) {
                                        selectedExamplePOS = (selectedExamplePOS == pos) ? "全部" : pos
                                        showAllExamples = false
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 420)
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(visible) { example in
                    exampleRow(example)
                    if example.id != visible.last?.id {
                        Divider().overlay(LFColor.borderSubtle)
                    }
                }
            }

            if examples.count > 3 {
                Button {
                    withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                        showAllExamples.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(showAllExamples ? "收起例句" : "展开全部 \(examples.count) 条例句")
                        Image(systemName: showAllExamples ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            }

            Text("例句来源：Tatoeba（CC BY 2.0 FR）· Wiktionary / Kaikki（CC BY-SA 4.0 / GFDL）；AI 生成与机翻均单独标注。")
                .font(LFFont.caption(scale: scale, weight: .regular))
                .foregroundStyle(LFColor.textTertiary)
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    private func exampleRow(_ example: WordExample) -> some View {
        let isHovered = hoveredExampleID == example.id
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: LFSpacing.sm) {
                Text(highlightedExampleText(example.en, target: entry.word))
                    .font(LFFont.body(scale: scale, serif: true))
                    .foregroundStyle(LFColor.textPrimary)
                    .lfBodyLineSpacing()
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)

                // 操作按钮：悬停高亮显示（键盘/VoiceOver 下仍可达）
                HStack(spacing: 2) {
                    LFIconButton(systemImage: "speaker.wave.2", tooltip: "朗读例句", iconSize: 13) {
                        appModel.speech.speak(text: example.en, language: "en", accent: "us")
                    }
                    LFIconButton(systemImage: "bookmark", tooltip: "收藏例句", iconSize: 13) {
                        Task { await appModel.saveExampleSentence(example) }
                    }
                    LFIconButton(
                        systemImage: "text.alignleft",
                        tooltip: expandedExampleID == example.id ? "收起语法解析" : "语法解析",
                        active: expandedExampleID == example.id,
                        iconSize: 13
                    ) {
                        withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                            expandedExampleID = (expandedExampleID == example.id) ? nil : example.id
                        }
                    }
                }
                .opacity(isHovered || expandedExampleID == example.id ? 1 : 0.28)
                .animation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion), value: isHovered)
            }

            if !example.zh.isEmpty {
                Text(example.zh)
                    .font(LFFont.body(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                    .lfBodyLineSpacing()
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            } else if let translated = exampleTranslations[example.id] {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    LFBadge(style: .mt)
                    Text(translated)
                        .font(LFFont.body(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                        .lfBodyLineSpacing()
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            } else {
                Button {
                    translateExample(example)
                } label: {
                    Label(translatingExampleIDs.contains(example.id) ? "设备端翻译中…" : "翻译此句（设备端）", systemImage: "character.book.closed")
                }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                .disabled(translatingExampleIDs.contains(example.id))
            }

            if expandedExampleID == example.id {
                exampleGrammarView(example)
                    .transition(.opacity)
            }

            HStack(spacing: 6) {
                Text(sourceLabel(example.source))
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textTertiary)
                if let pos = example.pos, !pos.isEmpty {
                    LFBadge(style: .pos(pos))
                }
                if example.isAIGenerated {
                    LFBadge(style: .ai)
                }
            }
        }
        .padding(.vertical, LFSpacing.md)
        .onHover { hovering in
            if hovering { hoveredExampleID = example.id }
            else if hoveredExampleID == example.id { hoveredExampleID = nil }
        }
    }

    private func filterPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(LFFont.footnote(scale: scale, weight: .medium))
                .foregroundStyle(active ? LFColor.accentSoftText : LFColor.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(active ? LFColor.accentSoft : LFColor.fill)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func exampleGrammarView(_ example: WordExample) -> some View {
        let analysis = SentenceAnalyzer.analyze(sentence: example.en)
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(analysis.tone) · \(analysis.wordCount) 词 · \(analysis.clauseHint)")
                .font(LFFont.footnote(scale: scale, weight: .semibold))
                .foregroundStyle(LFColor.textSecondary)
            ForEach(analysis.structures.prefix(3)) { note in
                Text("\(note.title)：\(note.detail)")
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(LFSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LFColor.fill)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
    }

    // MARK: - 3. Roots Card

    private var rootsCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSectionHeader(title: "词根词缀") {
                sourceTag("LexiFlow 词根库")
            }
            LFRootFormula(roots: roots)
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    // MARK: - 4. Relations Card (Unified LFRelationGrid)

    private var relationsCard: some View {
        // 5. 近义词/反义词优先展示综合（5 源去重），完全复用现有 LFRelationGrid 样式，无数据则兜底本地 WordNet
        let onlineSyns = aggregated?.synonyms ?? []
        let onlineAnts = aggregated?.antonyms ?? []
        let useOnline = !onlineSyns.isEmpty || !onlineAnts.isEmpty
        let mergedRelations: [WordRelation] = {
            if !useOnline { return entry.relations }
            var out: [WordRelation] = []
            var seen = Set<String>()
            for s in onlineSyns where seen.insert("syn:\(s.lowercased())").inserted {
                out.append(WordRelation(type: .synonym, word: s))
            }
            for a in onlineAnts where seen.insert("ant:\(a.lowercased())").inserted {
                out.append(WordRelation(type: .antonym, word: a))
            }
            for r in entry.relations where seen.insert("\(r.type.rawValue):\(r.word.lowercased())").inserted {
                out.append(r)
            }
            return out
        }()

        return VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSectionHeader(title: "近义词与反义词") {
                sourceTag(useOnline ? "在线综合 · WordNet 3.1" : "WordNet 3.1 · OEWN 2026", accent: useOnline)
            }
            LFRelationGrid(
                relations: mergedRelations,
                glosses: glossesMap,
                onSelect: { word in selectRelated(word) }
            )
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    // MARK: - 5. Collocations Card

    private var groupedCollocations: [(pos: String, items: [WordCollocation])] {
        var order: [String] = []
        var buckets: [String: [WordCollocation]] = [:]
        for item in entry.collocationItems {
            let key = item.posGroup.isEmpty ? "搭配" : item.posGroup
            if buckets[key] == nil {
                order.append(key)
                buckets[key] = []
            }
            buckets[key]?.append(item)
        }
        return order.map { ($0, buckets[$0] ?? []) }
    }

    private var collocationsCard: some View {
        // 3. 高频词语搭配优先采用有道；无数据或断网则兜底本地 Tatoeba · Kaikki
        let youdaoCollocs: [WordCollocation] = (aggregated?.collocations ?? [])
            .filter { $0.source == "有道" }
            .enumerated()
            .map { idx, item in
                WordCollocation(posGroup: "短语", phrase: item.phrase, translation: item.translation, slot: "phrase", freqTier: idx < 3 ? 1 : 2)
            }
        let useYoudao = !youdaoCollocs.isEmpty
        let allItems = useYoudao ? youdaoCollocs : entry.collocationItems
        let slots: [String] = useYoudao ? ["全部"] : (["全部"] + groupedCollocations.map(\.pos))
        let filteredItems: [WordCollocation] = selectedCollocationSlot == "全部"
            ? allItems
            : allItems.filter { ($0.posGroup.isEmpty ? "搭配" : $0.posGroup) == selectedCollocationSlot }
        let visibleItems = showAllCollocations ? filteredItems : Array(filteredItems.prefix(6))

        return VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSectionHeader(
                title: "高频词语搭配",
                count: allItems.isEmpty ? entry.collocations.count : allItems.count
            ) {
                sourceTag(useYoudao ? "有道词典" : "Tatoeba · Kaikki 语料", accent: useYoudao)
            }
            if !allItems.isEmpty {
                if slots.count > 2 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: LFSpacing.xs) {
                            ForEach(slots, id: \.self) { slot in
                                let active = selectedCollocationSlot == slot
                                Button {
                                    selectedCollocationSlot = slot
                                } label: {
                                    Text(slot)
                                        .font(LFFont.footnote(scale: scale, weight: active ? .semibold : .regular))
                                        .foregroundStyle(active ? LFColor.accent : LFColor.textSecondary)
                                        .padding(.horizontal, LFSpacing.sm)
                                        .padding(.vertical, 4)
                                        .background(active ? LFColor.accentSoft : LFColor.fill)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(visibleItems.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .center, spacing: LFSpacing.sm) {
                            collocationTierDots(tier: item.freqTier)
                            Button {
                                selectRelated(item.phrase)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: LFSpacing.xs) {
                                        Text(item.phrase)
                                            .font(LFFont.callout(scale: scale, weight: .medium))
                                            .foregroundStyle(LFColor.textPrimary)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .textSelection(.enabled)
                                        if !item.posGroup.isEmpty {
                                            Text(item.posGroup)
                                                .font(LFFont.caption(scale: scale))
                                                .foregroundStyle(LFColor.textTertiary)
                                        }
                                    }
                                    if !item.translation.isEmpty {
                                        HStack(spacing: LFSpacing.xs) {
                                            if let src = item.zhSource, src == "mt" || src == "ai" {
                                                Text(src == "ai" ? "AI" : "机翻")
                                                    .font(LFFont.caption(scale: scale, weight: .medium))
                                                    .foregroundStyle(LFColor.textTertiary)
                                                    .padding(.horizontal, 4)
                                                    .padding(.vertical, 1)
                                                    .background(LFColor.fill)
                                                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous))
                                            }
                                            Text(item.translation)
                                                .font(LFFont.footnote(scale: scale))
                                                .foregroundStyle(LFColor.textSecondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    if let ex = item.exampleEN, !ex.isEmpty {
                                        Text("“\(ex)”")
                                            .font(LFFont.caption(scale: scale))
                                            .foregroundStyle(LFColor.textTertiary)
                                            .lineLimit(2)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("查询搭配「\(item.phrase)」")

                            HStack(spacing: LFSpacing.xs) {
                                Button {
                                    appModel.speech.speak(text: item.phrase, language: "en-US", accent: "us")
                                } label: {
                                    Image(systemName: "speaker.wave.2")
                                        .font(LFFont.caption(scale: scale))
                                        .foregroundStyle(LFColor.textTertiary)
                                }
                                .buttonStyle(.plain)
                                .help("朗读搭配")

                                Button {
                                    Task {
                                        await appModel.collectCollocation(word: entry.word, phrase: item.phrase, translation: item.translation)
                                    }
                                } label: {
                                    Image(systemName: "star")
                                        .font(LFFont.caption(scale: scale))
                                        .foregroundStyle(LFColor.textTertiary)
                                }
                                .buttonStyle(.plain)
                                .help("收藏该搭配到生词本语境")
                            }
                        }
                        .padding(.vertical, LFSpacing.sm)

                        if item.phrase != visibleItems.last?.phrase {
                            Divider().overlay(LFColor.borderSubtle)
                        }
                    }
                }

                if filteredItems.count > 6 {
                    Button {
                        showAllCollocations.toggle()
                    } label: {
                        Text(showAllCollocations ? "收起搭配" : "展开全部 \(filteredItems.count) 条搭配 ▾")
                            .font(LFFont.footnote(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.accent)
                    }
                    .buttonStyle(.plain)
                }
            } else if entry.collocations.isEmpty {
                Text("暂无语料搭配数据，可在右侧 AI 助手中生成该词的常用搭配。")
                    .font(LFFont.callout(scale: scale))
                    .foregroundStyle(LFColor.textTertiary)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 150), spacing: LFSpacing.sm, alignment: .leading)],
                    alignment: .leading,
                    spacing: LFSpacing.sm
                ) {
                    ForEach(Array(entry.collocations.enumerated()), id: \.offset) { idx, phrase in
                        Button {
                            selectRelated(phrase)
                        } label: {
                            HStack(spacing: 5) {
                                if idx < 2 {
                                    Image(systemName: "flame.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(LFColor.warning)
                                }
                                Text(phrase)
                                    .font(LFFont.callout(scale: scale, weight: .medium))
                                    .foregroundStyle(LFColor.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(LFColor.fill)
                            .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("查询搭配「\(phrase)」")
                    }
                }
            }
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    // MARK: - 6. Forms Card

    private var formsCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSectionHeader(title: "词形变化") {
                sourceTag("ECDICT 词形库")
            }
            VStack(alignment: .leading, spacing: LFSpacing.sm) {
                ForEach(Array(formItems.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                        Text(item.label)
                            .font(LFFont.footnote(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                            .frame(width: 92, alignment: .leading)
                        Button {
                            selectRelated(item.value)
                        } label: {
                            Text(item.value)
                                .font(LFFont.callout(scale: scale, weight: .medium))
                                .foregroundStyle(LFColor.accent)
                        }
                        .buttonStyle(.plain)
                        .help("查询 \(item.value)")
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    // MARK: - 7. Etymology & Memory Card

    private var etymologyMemoryCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSectionHeader(title: "历史词源与记忆") {
                sourceTag("Wiktionary · Kaikki")
            }

            if let etymology = entry.etymology, !etymology.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    LFOverline(title: "历史词源")
                    Text(etymology)
                        .font(LFFont.body(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                        .lfBodyLineSpacing()
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    if let source = entry.etymologySource, !source.isEmpty {
                        Text("来源：\(source)（Wiktionary / Kaikki · CC BY-SA 4.0 / GFDL）")
                            .font(LFFont.caption(scale: scale, weight: .regular))
                            .foregroundStyle(LFColor.textTertiary)
                    }
                }
                Divider().overlay(LFColor.borderSubtle)
            }

            VStack(alignment: .leading, spacing: LFSpacing.sm) {
                LFOverline(title: "记忆技巧", systemImage: "lightbulb.fill", tint: LFColor.warning)
                Text(memoryFormula)
                    .font(LFFont.body(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                    .lfBodyLineSpacing()
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Text(memoryTip)
                    .font(LFFont.callout(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                    .lfBodyLineSpacing()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    // MARK: - 8. Grammar Card (Collapsed by Default)

    private var grammarCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            Button {
                withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                    showGrammarCard.toggle()
                }
            } label: {
                HStack(spacing: LFSpacing.sm) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(LFColor.textTertiary)
                        .rotationEffect(.degrees(showGrammarCard ? 90 : 0))
                    Text("语法与用法")
                        .font(LFFont.title2(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                    Text("\(grammarNotes.count)")
                        .font(LFFont.caption(scale: scale, weight: .medium).monospacedDigit())
                        .foregroundStyle(LFColor.textTertiary)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showGrammarCard {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    ForEach(grammarNotes) { note in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(note.title)
                                .font(LFFont.callout(scale: scale, weight: .medium))
                                .foregroundStyle(LFColor.textPrimary)
                            Text(note.detail)
                                .font(LFFont.body(scale: scale))
                                .foregroundStyle(LFColor.textSecondary)
                                .lfBodyLineSpacing()
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    // MARK: - Helpers

    private func selectRelated(_ word: String) {
        if let onSelectWord {
            onSelectWord(word)
        } else {
            appModel.lookupRelatedWord(word)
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

    private func exampleCategoryLabel(_ example: WordExample) -> String {
        if let cat = example.category, !cat.isEmpty { return cat }
        return example.source.contains("kaikki") ? "词典例句" : "双语例句"
    }

    private func sourceLabel(_ source: String) -> String {
        if source.contains("kaikki") { return "Wiktionary · Kaikki" }
        if source.contains("tatoeba") { return "Tatoeba" }
        return source
    }

    private var memoryFormula: String {
        let meaningful = roots.filter { $0.kind != .note }
        guard !meaningful.isEmpty else { return "\(entry.word) 为整体记忆词，建议结合例句与读音记忆。" }
        let parts = meaningful.map { "\($0.text)（\($0.meaning)）" }
        return "\(entry.word) = " + parts.joined(separator: " + ")
    }

    private var memoryTip: String {
        if let first = allExamples.first, !first.en.isEmpty {
            return "将 \(entry.word) 与原句语境绑定，复习时尝试自己替换主语造一句。"
        }
        return "先掌握首义，再通过真实阅读和间隔复习固化记忆。"
    }

    private var examTagItems: [String] {
        var result: [String] = []
        if entry.oxford3000 { result.append("Oxford 3000") }
        result.append(contentsOf: entry.examTags.map { $0.uppercased() })
        return result
    }

    private var freqTagItems: [String] {
        var result: [String] = []
        if let collins = entry.collinsLevel, collins > 0 { result.append("Collins \(collins)★") }
        if let bnc = entry.bncRank { result.append("BNC \(bnc)") }
        if let frq = entry.frqRank { result.append("COCA \(frq)") }
        return result
    }

    private func dueLabel(_ date: Date) -> String {
        let cal = Calendar.current
        if date <= Date() { return "已到期" }
        if cal.isDateInToday(date) { return "今天" }
        if cal.isDateInTomorrow(date) { return "明天" }
        let days = cal.dateComponents([.day], from: Date(), to: date).day ?? 1
        return "\(max(1, days)) 天后"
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
    private func collocationTierDots(tier: Int) -> some View {
        let filled = max(1, min(3, 4 - tier))
        return HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { idx in
                Circle()
                    .fill(idx < filled ? LFColor.accent : LFColor.borderSubtle)
                    .frame(width: 5, height: 5)
            }
        }
        .help(filled == 3 ? "核心搭配" : (filled == 2 ? "常用搭配" : "进阶搭配"))
    }

    private var activeGoogleResult: TranslationResult? {
        guard let res = appModel.translateResult,
              appModel.translateInput.trimmed.normalizedWordKey == entry.normalizedWord else {
            return nil
        }
        return res
    }

    private func highlightedExampleText(_ sentence: String, target: String) -> AttributedString {
        var attr = AttributedString(sentence)
        let needle = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return attr }
        var searchRange = attr.startIndex..<attr.endIndex
        while let found = attr[searchRange].range(of: needle, options: [.caseInsensitive]) {
            attr[found].foregroundColor = LFColor.accent
            attr[found].inlinePresentationIntent = .stronglyEmphasized
            searchRange = found.upperBound..<attr.endIndex
        }
        return attr
    }

    private func sourceTag(_ text: String, accent: Bool = false) -> some View {
        Text("出自：\(text)")
            .font(LFFont.caption(scale: scale, weight: .medium))
            .foregroundStyle(accent ? LFColor.accent : LFColor.textTertiary)
            .padding(.horizontal, LFSpacing.xs)
            .padding(.vertical, 2)
            .background(accent ? LFColor.accentSoft : LFColor.fill)
            .clipShape(RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous))
    }
}

extension WordStudyPanel where Footer == EmptyView {
    init(entry: WordEntry,
         relationGlosses: [String: String]? = nil,
         userExamples: [WordExample]? = nil,
         onSelectWord: ((String) -> Void)? = nil,
         contentPaddingHorizontal: CGFloat = 0,
         showsHeaderCard: Bool = true) {
        self.init(
            entry: entry,
            relationGlosses: relationGlosses,
            userExamples: userExamples,
            onSelectWord: onSelectWord,
            contentPaddingHorizontal: contentPaddingHorizontal,
            showsHeaderCard: showsHeaderCard
        ) {
            EmptyView()
        }
    }
}
