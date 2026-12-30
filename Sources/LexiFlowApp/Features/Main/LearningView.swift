import SwiftUI
import AppKit
import LexiFlowCore

struct LearningView: View {
    @EnvironmentObject var appModel: AppModel
    @State private var selectedMode: ReviewMode = .flashcard
    @State private var showMoreTraining = false

    private var session: ReviewSessionModel { appModel.reviewSession }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if let error = session.errorMessage {
                    ErrorBanner(message: error, actionTitle: "重试", action: {
                        Task { await session.start(newSession: true) }
                    })
                }
                if session.isActive || session.justFinished {
                    activeCardArea
                } else {
                    overview
                }
            }
            .padding(24)
            .frame(maxWidth: 1080, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            selectedMode = appModel.prefs.reviewMode
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            SectionTitle(title: "深度学习", subtitle: "FSRS 间隔复习 · 查词频次优先级 · 每日限额")
            Spacer()
            if session.isActive {
                Text(session.progressText)
                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
                StatCard(title: "今日待复习", value: "\(appModel.stats.dueReview)", systemImage: "clock.arrow.circlepath", tint: Theme.accent)
                StatCard(title: "可学新词", value: "\(appModel.stats.newAvailable)", systemImage: "sparkles", tint: Theme.success)
                StatCard(title: "今日已复习", value: "\(appModel.stats.todayReviews)", systemImage: "checkmark.circle", tint: Theme.warning)
                StatCard(title: "保留率估计", value: String(format: "%.0f%%", appModel.stats.retentionEstimate * 100), systemImage: "chart.line.uptrend.xyaxis", tint: Theme.accent)
            }

            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(title: "今日学习", subtitle: "每日新词 \(appModel.prefs.dailyNewLimit) 个、复习 \(appModel.prefs.dailyReviewLimit) 张；复习与新词按 3:1 交错")
                let remaining = appModel.stats.dueReview + appModel.stats.newAvailable
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("今日待完成")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                        Text("\(remaining) 个单词")
                            .font(.system(size: 26, weight: .semibold, design: .rounded))
                            .foregroundStyle(remaining > 0 ? Theme.accent : Theme.success)
                    }
                    Spacer()
                    Button {
                        Task { await appModel.beginReview(mode: selectedMode) }
                    } label: {
                        Label(remaining > 0 ? "继续今日学习" : "开始今日学习", systemImage: "play.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!appModel.isReady)
                }
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showMoreTraining.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .rotationEffect(.degrees(showMoreTraining ? 90 : 0))
                        Text("更多训练")
                            .font(.system(size: 13, weight: .medium))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showMoreTraining ? "收起更多训练" : "展开更多训练")
                .accessibilityValue(showMoreTraining ? "已展开" : "已收起")

                if showMoreTraining {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Text("模式")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                            Picker("复习模式", selection: $selectedMode) {
                                ForEach(ReviewMode.allCases, id: \.self) { mode in
                                    Text(mode.title).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 360)
                            Spacer()
                        }
                        Text(modeDescription(selectedMode))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("刷新队列") {
                            Task { await appModel.beginReview(mode: selectedMode) }
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                    .padding(.top, 4)
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBackground()

            learningMediaCard

            if appModel.stats.dueReview + appModel.stats.newAvailable == 0 {
                HStack(spacing: 10) {
                    Image(systemName: "leaf.fill")
                        .foregroundStyle(Theme.success)
                    Text(appModel.stats.totalVocab == 0 ? "还没有收藏的词。先用 ⌥D 划词并收藏，再回来复习。" : "今天没有到期卡片了。按 FSRS 排程，它们会在合适的时间再次出现。")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.success.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    @ViewBuilder
    private var learningMediaCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "学习视频与拓展", subtitle: "仅提供官方外链，不内嵌、不抓取第三方视频内容")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                mediaLinkButton(title: "BBC Learning English", subtitle: "英语教学与新闻英语", systemImage: "play.tv", url: "https://www.bbc.co.uk/learningenglish/")
                mediaLinkButton(title: "VOA Learning English", subtitle: "慢速英语与新闻英语", systemImage: "waveform", url: "https://learningenglish.voanews.com/")
                mediaLinkButton(title: "TED Talks", subtitle: "演讲与学术英语", systemImage: "mic.fill", url: "https://www.ted.com/talks")
                mediaLinkButton(title: "YouTube 英语学习", subtitle: "搜索单词讲解视频", systemImage: "play.rectangle", url: "https://www.youtube.com/results?search_query=english+learning")
            }
            Text("外链将在默认浏览器打开；LexiFlow 不在应用内下载或缓存第三方视频。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private func mediaLinkButton(title: String, subtitle: String, systemImage: String, url: String) -> some View {
        Button {
            if let target = URL(string: url) {
                NSWorkspace.shared.open(target)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 28, height: 28)
                    .background(Theme.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.fill.opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    @ViewBuilder
    private var activeCardArea: some View {
        if session.justFinished {
            finishedView
        } else if let card = session.currentCard {
            sessionCard(card)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        }
    }

    private var finishedView: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 40))
                .foregroundStyle(Theme.success)
            Text("本组复习完成")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("今日已复习 \(appModel.stats.todayReviews) 张，继续按自己的节奏来。")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
            HStack(spacing: 10) {
                Button("再加载一组") {
                    Task { await appModel.beginReview(mode: selectedMode) }
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("返回概览") {
                    session.reset()
                    Task { await appModel.refreshStats() }
                }
                .buttonStyle(SecondaryButtonStyle())
                Button("查看统计") {
                    appModel.section = .statistics
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .cardBackground()
    }

    private func sessionCard(_ card: DueCard) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Text(session.mode.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Theme.fill)
                    .clipShape(Capsule())
                if card.isNew {
                    Text("新词")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Theme.accentSoft)
                        .clipShape(Capsule())
                }
                if card.lookupCount > 0 {
                    Text("查询 \(card.lookupCount) 次")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                Button("结束本组") {
                    session.reset()
                }
                .buttonStyle(GhostButtonStyle())
            }

            if session.mode == .cloze, let cloze = session.clozeResult(for: card), cloze.didReplace {
                Text(cloze.blankedSentence)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if session.showAnswer {
                    Divider()
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(cloze.answer)
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        if let phonetic = card.phonetic, !phonetic.isEmpty {
                            Text(phonetic)
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    revealedContent(card)
                }
            } else if session.mode == .choice {
                if !session.showAnswer {
                    ChoiceRecallView(
                        card: card,
                        options: session.choiceOptions(for: card),
                        onCorrect: { session.reveal() }
                    )
                    .id(card.id)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(card.word)
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .textSelection(.enabled)
                        if let phonetic = card.phonetic, !phonetic.isEmpty {
                            Text(phonetic)
                                .font(.system(size: 13.5, design: .monospaced))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    Divider()
                    revealedContent(card)
                }
            } else if session.mode.requiresTyping {
                if !session.showAnswer {
                    TypedRecallInput(
                        card: card,
                        mode: session.mode,
                        onSpeak: {
                            appModel.speech.speak(text: card.word, language: "en", accent: "us")
                        },
                        onCorrect: {
                            session.reveal()
                        }
                    )
                    .id(card.id)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(card.word)
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .textSelection(.enabled)
                        if let phonetic = card.phonetic, !phonetic.isEmpty {
                            Text(phonetic)
                                .font(.system(size: 13.5, design: .monospaced))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    Divider()
                    revealedContent(card)
                }
            } else if session.mode == .speaking {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(card.word)
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .textSelection(.enabled)
                        if let phonetic = card.phonetic, !phonetic.isEmpty {
                            Text(phonetic)
                                .font(.system(size: 13.5, design: .monospaced))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Button {
                            appModel.speech.speak(text: card.word, language: "en", accent: "us")
                        } label: {
                            Label("朗读", systemImage: "speaker.wave.2.fill")
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                    if let context = card.contexts.first {
                        Text(context.sentence)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        if let translation = context.sentenceTranslation, !translation.isEmpty {
                            Text(translation)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    Text("先大声读出单词与例句，再尝试用它造一个句子；完成后显示答案自评。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textTertiary)
                }
                if session.showAnswer {
                    Divider()
                    revealedContent(card)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(card.word)
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .textSelection(.enabled)
                    if let phonetic = card.phonetic, !phonetic.isEmpty {
                        Text(phonetic)
                            .font(.system(size: 13.5, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                if session.showAnswer {
                    Divider()
                    revealedContent(card)
                } else {
                    Text("先在心中回忆它的含义，再显示答案。")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textTertiary)
                }
            }

            if !session.showAnswer {
                Button {
                    session.reveal()
                } label: {
                    HStack(spacing: 6) {
                        Text("显示答案")
                        Text("Space")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle(fullWidth: true))
                .keyboardShortcut(.space, modifiers: [])
            } else {
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        ForEach(ReviewRating.allCases, id: \.self) { rating in
                            Button {
                                Task {
                                    await session.rate(rating)
                                    await appModel.refreshStats()
                                }
                            } label: {
                                VStack(spacing: 3) {
                                    Text(rating.label)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Theme.ratingColor(rating))
                                    Text(session.intervals[rating] ?? "—")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Theme.ratingTint(rating))
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(Theme.ratingColor(rating).opacity(0.35), lineWidth: 0.9)
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(session.isBusy)
                            .keyboardShortcut(KeyEquivalent(Character(String(rating.rawValue))), modifiers: [])
                            .accessibilityLabel("\(rating.label)，下次间隔 \(session.intervals[rating] ?? "未知")")
                        }
                    }
                    HStack {
                        Text("按 1–4 评分 · Space 翻面")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textTertiary)
                        Spacer()
                        if session.canUndo {
                            Button("撤销上一次评分 (⌘Z)") {
                                Task {
                                    await session.undo()
                                    await appModel.refreshStats()
                                }
                            }
                            .buttonStyle(GhostButtonStyle())
                            .keyboardShortcut("z", modifiers: .command)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground(padding: 22)
    }

    private func modeDescription(_ mode: ReviewMode) -> String {
        switch mode {
        case .flashcard:
            return "闪卡模式先回忆词义，再翻面查看释义与语境。"
        case .cloze:
            return "填空模式会从语境原句中挖去目标词，考查在真实语境中的回忆；没有语境的词会自动跳过填空。"
        case .spelling:
            return "拼写模式根据中文释义输入正确单词，适合检验主动拼写能力。"
        case .listening:
            return "听写模式播放单词发音，根据听到的声音输入单词；可重复播放。"
        case .speaking:
            return "口语模式展示单词与例句，跟读并尝试造句后自评。"
        case .choice:
            return "选择测试显示中文释义，从四个英文单词中选出正确项；答错可重试。"
        }
    }

    @ViewBuilder
    private func revealedContent(_ card: DueCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer()
                Button {
                    var parts: [String] = []
                    if let preview = card.definitionPreview, !preview.isEmpty { parts.append("释义：\(preview)") }
                    if let context = card.contexts.first {
                        parts.append("语境：\(context.sentence)" + (context.sentenceTranslation.map { "（\($0)）" } ?? ""))
                    }
                    appModel.presentAIAssistant(task: .wordExplanation, input: card.word, context: parts.joined(separator: "\n"))
                } label: {
                    Label("AI 讲解", systemImage: "sparkles")
                }
                .buttonStyle(GhostButtonStyle())
            }
            let definitionText = (card.definitionPreview?.isEmpty == false ? card.definitionPreview : session.currentEntry?.definitionZH) ?? ""
            if !definitionText.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("释义")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                        Spacer()
                        if let entry = session.currentEntry {
                            SourceBadge(source: entry.source)
                        }
                    }
                    let groups = DictionaryDefinitionFormatter.parseChinese(definitionText)
                    if !groups.isEmpty {
                        DefinitionListView(groups: Array(groups.prefix(4)), maxSensesPerGroup: 4)
                    } else {
                        Text(definitionText)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let entry = session.currentEntry {
                let roots = WordRootsView.merged(dictionaryRoots: entry.dictionaryRoots, word: card.word)
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("词根词缀")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                    if roots.isEmpty {
                        Text("暂无词根词缀数据")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textTertiary)
                    } else {
                        WordRootsView(roots: roots, compact: true)
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("近义词与反义词")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                    WordRelationsView(relations: entry.relations,
                                      compact: true,
                                      glosses: session.currentRelationGlosses)
                }
                if !entry.collocations.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("常见搭配")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
                            ForEach(Array(entry.collocations.prefix(6)), id: \.self) { phrase in
                                Text(phrase)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Theme.fill)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }
                    }
                }
                if !entry.examples.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("例句")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                        ForEach(Array(entry.examples.prefix(2))) { example in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(example.en)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                                if !example.zh.isEmpty {
                                    Text(example.zh)
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
            }
            if let context = card.contexts.first {
                HStack(alignment: .top, spacing: 8) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Theme.accent)
                        .frame(width: 3)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(context.sentence)
                            .font(.system(size: 13.5))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        if let translation = context.sentenceTranslation, !translation.isEmpty {
                            Text(translation)
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        if let app = context.sourceApp, !app.isEmpty {
                            Text("来自 \(app)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.fill.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }
}
