import SwiftUI
import AppKit
import LexiFlowCore

struct LearningView: View {
    @EnvironmentObject var appModel: AppModel
    @ObservedObject var session: ReviewSessionModel
    @ObservedObject var quiz: AIQuizModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedMode: ReviewMode = .flashcard
    @State private var showMediaLinks = false
    @State private var showCompactModes = false
    @State private var cardTransitionID = UUID()

    private var remaining: Int {
        appModel.stats.dueReview + appModel.stats.newAvailable
    }

    private var dailyGoalTotal: Int {
        max(1, appModel.stats.todayReviews + remaining)
    }

    private var progressFraction: Double {
        if remaining == 0 && appModel.stats.todayReviews > 0 { return 1.0 }
        return Double(appModel.stats.todayReviews) / Double(dailyGoalTotal)
    }

    private var estimatedMinutes: Int {
        max(1, Int(ceil(Double(remaining) * 18.0 / 60.0)))
    }

    var body: some View {
        Group {
            if quiz.isActive {
                AIQuizView(quiz: quiz)
            } else if session.isActive {
                focusSessionView
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: LFSpacing.xxl) {
                        if let error = session.errorMessage ?? quiz.errorMessage {
                            LFInlineError(message: error, actionTitle: "重试") {
                                if quiz.errorMessage != nil {
                                    quiz.start(appModel: appModel)
                                } else {
                                    Task { await session.start(newSession: true) }
                                }
                            }
                        }
                        if session.justFinished {
                            finishedView
                        } else {
                            overviewView
                        }
                    }
                    .padding(.horizontal, LFSpacing.xxxl)
                    .padding(.vertical, LFSpacing.xxl)
                    .frame(maxWidth: LFSpacing.dashboardMaxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(LFColor.bgWindow)
        .onAppear {
            selectedMode = appModel.prefs.reviewMode
        }
    }

    // MARK: - Overview

    private var overviewView: some View {
        VStack(alignment: .leading, spacing: LFSpacing.xxl) {
            Text("学习")
                .font(LFFont.title1(scale: scale))
                .foregroundStyle(LFColor.textPrimary)

            // Main Hero Row: Left Progress Card + Right Mode Selector Card
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: LFSpacing.lg) {
                    heroProgressCard
                        .frame(maxWidth: .infinity)
                    modeSelectorCard
                        .frame(width: 340)
                }
                VStack(alignment: .leading, spacing: LFSpacing.lg) {
                    heroProgressCard
                    compactModeDisclosure
                }
            }

            // 4 Equal KPI Stat Cards
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 200), spacing: LFSpacing.md)],
                spacing: LFSpacing.md
            ) {
                StatCard(title: "今日已复习", value: "\(appModel.stats.todayReviews)", systemImage: "checkmark.circle.fill", tint: LFColor.success)
                StatCard(title: "保留率估计", value: String(format: "%.0f%%", appModel.stats.retentionEstimate * 100), systemImage: "chart.line.uptrend.xyaxis", tint: LFColor.accent)
                StatCard(title: "待复习", value: "\(appModel.stats.dueReview)", systemImage: "clock.arrow.circlepath", tint: LFColor.warning)
                StatCard(title: "可学新词", value: "\(appModel.stats.newAvailable)", systemImage: "sparkles", tint: LFColor.info)
            }

            // AI 智能强化测验入口卡片（基于最近学习的单词，多题型互动出题）
            aiQuizEntryCard

            // Collapsed External Learning Video Links
            collapsedMediaCard
        }
    }

    private var aiQuizEntryCard: some View {
        let aiReady = appModel.ai.isReady(prefs: appModel.prefs)
        let localModelReady = appModel.ai.localModelManager.isInstalled
        return VStack(alignment: .leading, spacing: LFSpacing.lg) {
            HStack(alignment: .center, spacing: LFSpacing.sm) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(LFColor.ai)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: LFSpacing.sm) {
                        Text("AI 智能强化测验")
                            .font(LFFont.title3(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                        LFBadge(style: .custom(
                            text: aiReady ? appModel.ai.providerKind(from: appModel.prefs).title : (localModelReady ? "0.6B 已就绪" : "词典/AI 双模式"),
                            color: LFColor.ai
                        ))
                    }
                    Text("针对最近学习的单词智能命制选择题、语境填空、近义辨析、拼写填空与用法判断，答错一键回流 FSRS 复习队列。")
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
                Spacer(minLength: LFSpacing.md)
            }

            // Scope & Count Controls
            ViewThatFits(in: .horizontal) {
                HStack(spacing: LFSpacing.lg) {
                    scopePicker
                    Divider().frame(height: 22).overlay(LFColor.borderSubtle)
                    countPicker
                    Spacer()
                }
                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    scopePicker
                    countPicker
                }
            }

            // 6 Question Type Chips (Mixed + 5 concrete types)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 120), spacing: LFSpacing.sm)],
                spacing: LFSpacing.sm
            ) {
                ForEach(AIQuizQuestionType.allCases) { qType in
                    let active = quiz.questionType == qType
                    Button {
                        withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                            quiz.questionType = qType
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: qType.systemImage)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(active ? LFColor.ai : LFColor.textSecondary)
                            Text(qType.title)
                                .font(LFFont.footnote(scale: scale, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? LFColor.ai : LFColor.textPrimary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, LFSpacing.md)
                        .frame(height: 34)
                        .frame(maxWidth: .infinity)
                        .background(active ? LFColor.aiSoft : LFColor.fill)
                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                                .stroke(active ? LFColor.ai : .clear, lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: LFSpacing.sm) {
                Button {
                    quiz.start(appModel: appModel)
                } label: {
                    Label(aiReady ? "开始 AI 强化测验（\(quiz.questionCount) 题）" : "开始词典强化测验（\(quiz.questionCount) 题）",
                          systemImage: "sparkles")
                }
                .buttonStyle(LFButtonStyle(variant: .primary, size: .large))
                .disabled(!appModel.isReady || appModel.stats.totalVocab == 0)

                if !aiReady {
                    if localModelReady {
                        Button {
                            appModel.updatePrefs { $0.aiEnabled = true }
                            appModel.setAIProvider(.embedded)
                            quiz.start(appModel: appModel)
                        } label: {
                            Label("启用内置 0.6B 并出题", systemImage: "cpu")
                        }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .large))
                        .disabled(!appModel.isReady || appModel.stats.totalVocab == 0)
                    } else {
                        Button("配置 AI 引擎") {
                            appModel.openSettings(category: .ai)
                        }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .large))
                    }
                }

                Spacer()
                if appModel.stats.totalVocab == 0 {
                    Text("请先收藏至少 1 个单词")
                        .font(LFFont.caption(scale: scale, weight: .regular))
                        .foregroundStyle(LFColor.textTertiary)
                }
            }
        }
        .padding(LFSpacing.xl)
        .background(
            ZStack(alignment: .topLeading) {
                LFColor.surface
                RadialGradient(
                    colors: [LFColor.tint(LFColor.ai, .subtle), .clear],
                    center: .topTrailing,
                    startRadius: 10,
                    endRadius: 340
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous)
                .stroke(LFColor.tint(LFColor.ai, .strong), lineWidth: 1)
        )
    }

    private var scopePicker: some View {
        HStack(spacing: LFSpacing.xs) {
            Text("词源")
                .font(LFFont.footnote(scale: scale, weight: .medium))
                .foregroundStyle(LFColor.textTertiary)
            Picker("词源", selection: $quiz.scope) {
                ForEach(AIQuizWordScope.allCases) { s in
                    Text(s.title).tag(s)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 240)
        }
    }

    private var countPicker: some View {
        HStack(spacing: LFSpacing.xs) {
            Text("题量")
                .font(LFFont.footnote(scale: scale, weight: .medium))
                .foregroundStyle(LFColor.textTertiary)
            Picker("题量", selection: $quiz.questionCount) {
                Text("5 题").tag(5)
                Text("8 题").tag(8)
                Text("10 题").tag(10)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 170)
        }
    }

    private var heroProgressCard: some View {
        let isDone = remaining == 0 && appModel.stats.todayReviews > 0
        return VStack(alignment: .leading, spacing: LFSpacing.xl) {
            HStack(alignment: .center, spacing: LFSpacing.xxl) {
                LFProgressRing(
                    progress: progressFraction,
                    size: 96,
                    lineWidth: 9,
                    tint: LFColor.accent,
                    label: "\(appModel.stats.todayReviews)/\(dailyGoalTotal)",
                    isComplete: isDone
                )

                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    Text(isDone ? "今日目标已完成" : "今日学习进度")
                        .font(LFFont.title2(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)

                    if remaining > 0 {
                        HStack(spacing: LFSpacing.sm) {
                            LFBadge(style: .custom(text: "复习 \(appModel.stats.dueReview)", color: LFColor.accent))
                            LFBadge(style: .custom(text: "新词 \(appModel.stats.newAvailable)", color: LFColor.info))
                        }
                        Text("预计用时约 \(estimatedMinutes) 分钟 · 当前模式：\(selectedMode.title)")
                            .font(LFFont.footnote(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                    } else if appModel.stats.totalVocab == 0 {
                        Text("还没有收藏的词。先用 ⌥D 划词或在翻译中心收藏，再回来开始间隔复习。")
                            .font(LFFont.callout(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                            .lfBodyLineSpacing()
                    } else {
                        Text("所有到期卡片均已完成，按 FSRS 排程它们会在最佳记忆点再次出现。")
                            .font(LFFont.callout(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: LFSpacing.md) {
                Button {
                    Task { await appModel.beginReview(mode: selectedMode) }
                } label: {
                    HStack(spacing: LFSpacing.sm) {
                        Image(systemName: "play.fill")
                        Text(remaining > 0 ? (appModel.stats.todayReviews > 0 ? "继续今日学习" : "开始今日学习") : "刷新并检查队列")
                        LFKeycap(text: "Space", onAccent: true)
                    }
                }
                .buttonStyle(LFButtonStyle(variant: .primary, size: .hero))
                .disabled(!appModel.isReady)
                .keyboardShortcut(.space, modifiers: [])

                Spacer()
            }
        }
        .lfCard(padding: LFSpacing.xxl, cornerRadius: LFRadius.xl, elevation: .e0)
    }

    private var modeSelectorCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            HStack {
                LFOverline(title: "训练模式")
                Spacer()
                Button("刷新队列") {
                    Task { await appModel.beginReview(mode: selectedMode) }
                }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            }

            modeGrid
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.xl, elevation: .e0)
    }

    private var compactModeDisclosure: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            Button {
                withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                    showCompactModes.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(showCompactModes ? 90 : 0))
                    Text("更多训练（当前：\(selectedMode.title)）")
                        .font(LFFont.callout(scale: scale, weight: .medium))
                    Spacer()
                }
                .foregroundStyle(LFColor.textPrimary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showCompactModes {
                modeGrid
                    .transition(.opacity)
            }
        }
        .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    private var modeGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: LFSpacing.sm), GridItem(.flexible(), spacing: LFSpacing.sm)],
            spacing: LFSpacing.sm
        ) {
            ForEach(ReviewMode.allCases, id: \.self) { mode in
                let active = selectedMode == mode
                Button {
                    withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                        selectedMode = mode
                    }
                } label: {
                    HStack(spacing: LFSpacing.sm) {
                        Image(systemName: mode.systemImage)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(active ? LFColor.accent : LFColor.textSecondary)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mode.title)
                                .font(LFFont.callout(scale: scale, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? LFColor.accentSoftText : LFColor.textPrimary)
                            Text(shortHint(mode))
                                .font(LFFont.caption(scale: scale, weight: .regular))
                                .foregroundStyle(LFColor.textTertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 54)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(active ? LFColor.accentSoft : LFColor.fill)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.segmentContainer, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: LFRadius.segmentContainer, style: .continuous)
                            .stroke(active ? LFColor.accent : .clear, lineWidth: 1.5)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var collapsedMediaCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            Button {
                withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                    showMediaLinks.toggle()
                }
            } label: {
                HStack(spacing: LFSpacing.sm) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(LFColor.textTertiary)
                        .rotationEffect(.degrees(showMediaLinks ? 90 : 0))
                    Text("学习视频与拓展资源")
                        .font(LFFont.callout(scale: scale, weight: .medium))
                        .foregroundStyle(LFColor.textSecondary)
                    Spacer()
                    Text("官方外链")
                        .font(LFFont.caption(scale: scale, weight: .regular))
                        .foregroundStyle(LFColor.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showMediaLinks {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: LFSpacing.sm)], spacing: LFSpacing.sm) {
                    mediaLinkButton(title: "BBC Learning English", subtitle: "英语教学与新闻英语", systemImage: "play.tv", url: "https://www.bbc.co.uk/learningenglish/")
                    mediaLinkButton(title: "VOA Learning English", subtitle: "慢速英语与新闻英语", systemImage: "waveform", url: "https://learningenglish.voanews.com/")
                    mediaLinkButton(title: "TED Talks", subtitle: "演讲与学术英语", systemImage: "mic.fill", url: "https://www.ted.com/talks")
                    mediaLinkButton(title: "YouTube 英语学习", subtitle: "搜索单词讲解视频", systemImage: "play.rectangle", url: "https://www.youtube.com/results?search_query=english+learning")
                }
                .transition(.opacity)
            }
        }
        .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    private func mediaLinkButton(title: String, subtitle: String, systemImage: String, url: String) -> some View {
        Button {
            if let target = URL(string: url) { NSWorkspace.shared.open(target) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(LFColor.accent)
                    .frame(width: 28, height: 28)
                    .background(LFColor.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(LFFont.callout(scale: scale, weight: .medium))
                        .foregroundStyle(LFColor.textPrimary)
                    Text(subtitle)
                        .font(LFFont.caption(scale: scale, weight: .regular))
                        .foregroundStyle(LFColor.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(LFColor.textTertiary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LFColor.fill)
            .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Focus Mode Session

    private var focusSessionView: some View {
        VStack(spacing: 0) {
            // Focus Top Bar
            HStack(spacing: LFSpacing.lg) {
                Button {
                    session.reset()
                    Task { await appModel.refreshStats() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                        Text("结束")
                            .font(LFFont.callout(scale: scale, weight: .medium))
                    }
                    .foregroundStyle(LFColor.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(LFColor.fill)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.escape, modifiers: [])
                .help("结束本组复习并保留进度 Esc")

                LFProgressBar(progress: session.progressFraction, height: 4)

                Text(session.progressText)
                    .font(LFFont.caption(scale: scale, weight: .semibold).monospacedDigit())
                    .foregroundStyle(LFColor.textSecondary)
            }
            .padding(.horizontal, LFSpacing.xxxl)
            .frame(height: 52)
            .background(LFColor.surface)

            Divider().overlay(LFColor.borderSubtle)

            if let card = session.currentCard {
                ScrollView {
                    VStack(spacing: LFSpacing.xl) {
                        // Meta bar above card
                        HStack(spacing: LFSpacing.sm) {
                            Menu {
                                ForEach(ReviewMode.allCases, id: \.self) { m in
                                    Button(m.title) { session.mode = m }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: session.mode.systemImage)
                                        .font(.system(size: 11))
                                    Text(session.mode.title)
                                        .font(LFFont.footnote(scale: scale, weight: .medium))
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 9, weight: .semibold))
                                }
                                .foregroundStyle(LFColor.textSecondary)
                                .padding(.horizontal, 10)
                                .frame(height: 26)
                                .background(LFColor.fill)
                                .clipShape(Capsule())
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()

                            if card.isNew {
                                LFBadge(style: .custom(text: "新词", color: LFColor.info))
                            }
                            if card.lookupCount > 0 {
                                Text("查过 \(card.lookupCount) 次")
                                    .font(LFFont.caption(scale: scale, weight: .regular))
                                    .foregroundStyle(LFColor.textTertiary)
                            }
                            Spacer()
                            if session.showAnswer {
                                Button {
                                    openAIExplain(for: card)
                                } label: {
                                    Label("AI 讲解", systemImage: "sparkles")
                                }
                                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                            }
                        }
                        .frame(maxWidth: LFSpacing.focusCardMaxWidth)

                        // Focus Card
                        focusCard(card)
                            .id(cardTransitionID)
                            .transition(reduceMotion ? .opacity : .asymmetric(
                                insertion: .opacity.combined(with: .offset(x: 24)),
                                removal: .opacity.combined(with: .offset(x: -24))
                            ))
                    }
                    .padding(.horizontal, LFSpacing.xxl)
                    .padding(.vertical, LFSpacing.xxl)
                    .frame(maxWidth: .infinity)
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func focusCard(_ card: DueCard) -> some View {
        VStack(alignment: .leading, spacing: LFSpacing.xl) {
            // Card Prompt
            cardPrompt(card)

            // Answer Section (Staggered Reveal)
            if session.showAnswer {
                Divider().overlay(LFColor.borderSubtle)
                revealedContent(card)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
            }

            // Bottom Action / Rating Bar
            if !session.showAnswer {
                HStack {
                    Spacer()
                    Button {
                        withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                            session.reveal()
                        }
                    } label: {
                        HStack(spacing: LFSpacing.sm) {
                            Text("显示答案")
                            LFKeycap(text: "Space")
                        }
                        .frame(minWidth: 180)
                    }
                    .buttonStyle(LFButtonStyle(variant: .secondary, size: .large))
                    .keyboardShortcut(.space, modifiers: [])
                    Spacer()
                }
                .padding(.top, LFSpacing.sm)
            } else {
                VStack(spacing: LFSpacing.md) {
                    LFRatingBar(
                        intervals: session.intervals,
                        compact: false,
                        isBusy: session.isBusy
                    ) { rating in
                        performRating(rating)
                    }

                    HStack {
                        Text("按 1–4 评分 · Space 翻面")
                            .font(LFFont.caption(scale: scale, weight: .regular))
                            .foregroundStyle(LFColor.textTertiary)
                        Spacer()
                        if session.canUndo {
                            Button("撤销上一次评分 (⌘Z)") {
                                Task {
                                    await session.undo()
                                    await appModel.refreshStats()
                                }
                            }
                            .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                            .keyboardShortcut("z", modifiers: .command)
                        }
                    }
                }
            }
        }
        .padding(LFSpacing.xxxl)
        .frame(maxWidth: LFSpacing.focusCardMaxWidth, minHeight: session.showAnswer ? nil : 300, alignment: .center)
        .modifier(LFElevationModifier(level: .e1, cornerRadius: LFRadius.xl))
    }

    @ViewBuilder
    private func cardPrompt(_ card: DueCard) -> some View {
        if session.mode == .cloze, let cloze = session.clozeResult(for: card), cloze.didReplace {
            VStack(spacing: LFSpacing.lg) {
                Text(cloze.blankedSentence)
                    .font(LFFont.bodyLarge(scale: scale, serif: true))
                    .foregroundStyle(LFColor.textPrimary)
                    .lfBodyLargeLineSpacing()
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .textSelection(.enabled)
                if session.showAnswer {
                    wordFocusHeader(word: cloze.answer, phonetic: card.phonetic)
                }
            }
        } else if session.mode == .choice && !session.showAnswer {
            ChoiceRecallView(
                card: card,
                options: session.choiceOptions(for: card),
                onCorrect: {
                    withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                        session.reveal()
                    }
                }
            )
            .id(card.id)
        } else if session.mode.requiresTyping && !session.showAnswer {
            TypedRecallInput(
                card: card,
                mode: session.mode,
                onSpeak: { appModel.speech.speak(text: card.word, language: "en", accent: "us") },
                onCorrect: {
                    withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                        session.reveal()
                    }
                }
            )
            .id(card.id)
        } else {
            VStack(spacing: LFSpacing.md) {
                wordFocusHeader(word: card.word, phonetic: card.phonetic)

                if let context = card.contexts.first, !session.showAnswer {
                    Text("“\(context.sentence)”")
                        .font(LFFont.bodyLarge(scale: scale, serif: true))
                        .foregroundStyle(LFColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.top, LFSpacing.xs)
                }

                if !session.showAnswer {
                    Text(session.mode == .speaking ? "大声朗读单词并尝试造句，再显示答案自评" : "先在心中回忆含义，再按 Space 显示答案")
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textTertiary)
                        .padding(.top, LFSpacing.xs)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func wordFocusHeader(word: String, phonetic: String?) -> some View {
        VStack(spacing: LFSpacing.sm) {
            Text(word)
                .font(LFFont.wordFocus(scale: scale))
                .foregroundStyle(LFColor.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.65)
                .textSelection(.enabled)
            HStack(spacing: LFSpacing.sm) {
                if let phonetic, !phonetic.isEmpty {
                    Text("/\(phonetic)/")
                        .font(LFFont.phonetic(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
                LFIconButton(systemImage: "speaker.wave.2.fill", tooltip: "朗读发音", tint: LFColor.accent, size: 28, iconSize: 14) {
                    appModel.speech.speak(text: word, language: "en", accent: "us")
                }
            }
        }
    }

    @ViewBuilder
    private func revealedContent(_ card: DueCard) -> some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            let definitionText = (card.definitionPreview?.isEmpty == false ? card.definitionPreview : session.currentEntry?.definitionZH) ?? ""
            if !definitionText.isEmpty {
                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    HStack {
                        LFOverline(title: "释义")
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
                            .font(LFFont.body(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                            .lfBodyLineSpacing()
                    }
                }
            }

            if let entry = session.currentEntry {
                if !entry.examples.isEmpty {
                    Divider().overlay(LFColor.borderSubtle)
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        LFOverline(title: "例句")
                        ForEach(Array(entry.examples.prefix(2))) { ex in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(ex.en)
                                    .font(LFFont.bodyLarge(scale: scale, serif: true))
                                    .foregroundStyle(LFColor.textPrimary)
                                    .textSelection(.enabled)
                                if !ex.zh.isEmpty {
                                    Text(ex.zh)
                                        .font(LFFont.callout(scale: scale))
                                        .foregroundStyle(LFColor.textSecondary)
                                }
                            }
                        }
                    }
                }

                let roots = LFRootFormula.merged(dictionaryRoots: entry.dictionaryRoots, word: card.word)
                Divider().overlay(LFColor.borderSubtle)
                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    LFOverline(title: "词根词缀")
                    if roots.isEmpty {
                        Text("暂无词根词缀数据")
                            .font(LFFont.footnote(scale: scale))
                            .foregroundStyle(LFColor.textTertiary)
                    } else {
                        LFRootFormula(roots: roots, compact: true)
                    }
                }

                Divider().overlay(LFColor.borderSubtle)
                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    LFOverline(title: "近义词与反义词")
                    LFRelationGrid(
                        relations: entry.relations,
                        glosses: session.currentRelationGlosses,
                        compact: true
                    )
                }

                if !entry.collocations.isEmpty {
                    Divider().overlay(LFColor.borderSubtle)
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        LFOverline(title: "常见搭配")
                        LFFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                            ForEach(Array(entry.collocations.prefix(6)), id: \.self) { phrase in
                                Text(phrase)
                                    .font(LFFont.footnote(scale: scale, weight: .medium))
                                    .foregroundStyle(LFColor.textPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(LFColor.fill)
                                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                            }
                        }
                    }
                }
            }

            if let context = card.contexts.first {
                Divider().overlay(LFColor.borderSubtle)
                HStack(alignment: .top, spacing: LFSpacing.md) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(LFColor.accent)
                        .frame(width: 3)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(context.sentence)
                            .font(LFFont.body(scale: scale, serif: true))
                            .foregroundStyle(LFColor.textPrimary)
                            .textSelection(.enabled)
                        if let tr = context.sentenceTranslation, !tr.isEmpty {
                            Text(tr)
                                .font(LFFont.footnote(scale: scale))
                                .foregroundStyle(LFColor.textSecondary)
                        }
                        if let app = context.sourceApp, !app.isEmpty {
                            Text("来自 \(app)")
                                .font(LFFont.caption(scale: scale, weight: .regular))
                                .foregroundStyle(LFColor.textTertiary)
                        }
                    }
                }
                .padding(LFSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LFColor.fill)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
            }
        }
    }

    // MARK: - Completion Celebration View

    private var finishedView: some View {
        VStack(spacing: LFSpacing.xl) {
            LFProgressRing(progress: 1.0, size: 88, lineWidth: 8, tint: LFColor.success, isComplete: true)

            VStack(spacing: 6) {
                Text("本组复习完成")
                    .font(LFFont.title1(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                Text("今日已累计复习 \(appModel.stats.todayReviews) 张卡片，继续保持好节奏。")
                    .font(LFFont.callout(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
            }

            HStack(spacing: LFSpacing.md) {
                StatCard(title: "本组完成", value: "\(session.sessionReviewedCount) 张", systemImage: "checkmark.circle", tint: LFColor.accent)
                StatCard(title: "本组良好率", value: String(format: "%.0f%%", session.sessionAccuracy * 100), systemImage: "chart.line.uptrend.xyaxis", tint: LFColor.success)
                StatCard(title: "本组用时", value: session.sessionElapsedText, systemImage: "timer", tint: LFColor.info)
            }
            .frame(maxWidth: 620)

            let hardest = session.sessionHardestWords
            if !hardest.isEmpty {
                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    LFOverline(title: "本组重点巩固词", systemImage: "exclamationmark.triangle", tint: LFColor.warning)
                    HStack(spacing: LFSpacing.sm) {
                        ForEach(hardest, id: \.vocabID) { item in
                            Button {
                                session.reset()
                                appModel.section = .vocabulary
                                appModel.selectVocab(item.vocabID)
                            } label: {
                                HStack(spacing: 6) {
                                    Text(item.word)
                                        .font(LFFont.callout(scale: scale, weight: .semibold))
                                        .foregroundStyle(LFColor.textPrimary)
                                    Text("×\(item.count)")
                                        .font(LFFont.caption(scale: scale, weight: .medium))
                                        .foregroundStyle(LFColor.danger)
                                }
                                .padding(.horizontal, 12)
                                .frame(height: 32)
                                .background(LFColor.dangerSoft)
                                .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.top, LFSpacing.xs)
            }

            HStack(spacing: LFSpacing.md) {
                Button("再来一组") {
                    Task { await appModel.beginReview(mode: selectedMode) }
                }
                .buttonStyle(LFButtonStyle(variant: .primary, size: .large))

                Button("返回概览") {
                    session.reset()
                    Task { await appModel.refreshStats() }
                }
                .buttonStyle(LFButtonStyle(variant: .secondary, size: .large))

                Button("查看统计") {
                    session.reset()
                    appModel.section = .statistics
                }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .large))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, LFSpacing.huge)
        .lfCard(padding: LFSpacing.xxl, cornerRadius: LFRadius.xl, elevation: .e0)
    }

    // MARK: - Actions

    private func performRating(_ rating: ReviewRating) {
        Task {
            withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                cardTransitionID = UUID()
            }
            await session.rate(rating)
            await appModel.refreshStats()
            appModel.showToast("已评为「\(rating.label)」", actionTitle: "撤销 ⌘Z", duration: 5.0) {
                Task { @MainActor in
                    await session.undo()
                    await appModel.refreshStats()
                }
            }
        }
    }

    private func openAIExplain(for card: DueCard) {
        var parts: [String] = []
        if let preview = card.definitionPreview, !preview.isEmpty { parts.append("释义：\(preview)") }
        if let context = card.contexts.first {
            parts.append("语境：\(context.sentence)" + (context.sentenceTranslation.map { "（\($0)）" } ?? ""))
        }
        appModel.presentAIAssistant(task: .wordExplanation, input: card.word, context: parts.joined(separator: "\n"))
    }

    private func shortHint(_ mode: ReviewMode) -> String {
        switch mode {
        case .flashcard: return "看词回忆释义"
        case .cloze: return "原句挖空填空"
        case .spelling: return "看义主动拼写"
        case .listening: return "听音输入拼写"
        case .speaking: return "跟读并造句"
        case .choice: return "四选一快速测"
        }
    }
}
