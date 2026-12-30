import SwiftUI
import LexiFlowCore

/// 学习中心「AI 智能强化测验」专注作答与错题总结视图。
struct AIQuizView: View {
    @EnvironmentObject var appModel: AppModel
    @ObservedObject var quiz: AIQuizModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var typingFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            topProgressBar
            Divider().overlay(LFColor.borderSubtle)

            if quiz.isGenerating {
                generatingView
            } else if quiz.isFinished {
                summaryView
            } else if let question = quiz.currentQuestion {
                questionSessionView(question)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(LFColor.bgWindow)
    }

    // MARK: - Top Progress Bar

    private var topProgressBar: some View {
        HStack(spacing: LFSpacing.lg) {
            Button {
                quiz.reset()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                    Text("退出测验")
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
            .help("退出 AI 强化测验 Esc")

            LFProgressBar(
                progress: quiz.isGenerating ? quiz.generationFraction : quiz.progressFraction,
                height: 4,
                tint: LFColor.ai
            )

            Text(quiz.isGenerating ? "出题中" : quiz.progressText)
                .font(LFFont.caption(scale: scale, weight: .semibold).monospacedDigit())
                .foregroundStyle(LFColor.textSecondary)
                .fixedSize()
        }
        .padding(.horizontal, LFSpacing.xxxl)
        .frame(height: 52)
        .background(LFColor.surface)
    }

    // MARK: - Generating State

    private var generatingView: some View {
        VStack(spacing: LFSpacing.xl) {
            Spacer()
            ZStack {
                Circle()
                    .fill(LFColor.aiSoft)
                    .frame(width: 68, height: 68)
                Image(systemName: "sparkles")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(LFColor.ai)
            }

            VStack(spacing: LFSpacing.sm) {
                Text("正在为你定制强化测验")
                    .font(LFFont.title2(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                Text(quiz.generationProgressText)
                    .font(LFFont.callout(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                Text("引擎：\(quiz.engineLabel)")
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textTertiary)
            }

            ProgressView(value: quiz.generationFraction)
                .tint(LFColor.ai)
                .frame(maxWidth: 320)

            Button("取消生成") {
                quiz.cancelGeneration()
            }
            .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
            Spacer()
        }
        .padding(LFSpacing.xxxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Question Session

    private func questionSessionView(_ q: AIQuizQuestion) -> some View {
        ScrollView {
            VStack(spacing: LFSpacing.xl) {
                if let note = quiz.fallbackNote {
                    HStack(spacing: LFSpacing.sm) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(LFColor.info)
                        Text(note)
                            .font(LFFont.footnote(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                        Spacer()
                    }
                    .padding(.horizontal, LFSpacing.md)
                    .padding(.vertical, LFSpacing.sm)
                    .background(LFColor.infoSoft)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                    .frame(maxWidth: LFSpacing.focusCardMaxWidth)
                }

                // Meta badges
                HStack(spacing: LFSpacing.sm) {
                    LFBadge(style: .custom(text: q.type.badgeTitle, color: LFColor.accent))
                    if q.generatedByAI {
                        LFBadge(style: .ai)
                    } else {
                        LFBadge(style: .custom(text: "词典锚定题", color: LFColor.textSecondary))
                    }
                    Spacer()
                    Text("已答对 \(quiz.correctCount)/\(quiz.results.count)")
                        .font(LFFont.caption(scale: scale, weight: .medium).monospacedDigit())
                        .foregroundStyle(LFColor.textTertiary)
                }
                .frame(maxWidth: LFSpacing.focusCardMaxWidth)

                // Question Card
                VStack(alignment: .leading, spacing: LFSpacing.xl) {
                    VStack(alignment: .leading, spacing: LFSpacing.md) {
                        Text(q.prompt)
                            .font(LFFont.callout(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.textSecondary)

                        if let sentence = q.sentence, !sentence.isEmpty {
                            HStack(alignment: .top, spacing: LFSpacing.md) {
                                highlightedSentenceText(sentence, targetWord: q.word, revealWord: quiz.hasSubmittedCurrent)
                                    .font(LFFont.title3(scale: scale))
                                    .lfBodyLineSpacing()
                                    .textSelection(.enabled)
                                Spacer(minLength: 8)
                                LFIconButton(systemImage: "speaker.wave.2.fill", tooltip: "朗读例句", tint: LFColor.accent, iconSize: 14) {
                                    let spoken = sentence.replacingOccurrences(of: "____", with: q.word)
                                    appModel.speech.speak(text: spoken, language: "en", accent: "us")
                                }
                            }
                            .padding(LFSpacing.lg)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(LFColor.fill)
                            .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                        } else {
                            HStack(spacing: LFSpacing.md) {
                                Text(q.word)
                                    .font(LFFont.wordHero(scale: scale))
                                    .foregroundStyle(LFColor.textPrimary)
                                LFIconButton(systemImage: "speaker.wave.2.fill", tooltip: "朗读单词", tint: LFColor.accent, iconSize: 14) {
                                    appModel.speech.speak(text: q.word, language: "en", accent: "us")
                                }
                            }
                        }

                        if let hint = q.hint, !hint.isEmpty, (!q.type.isTypingQuestion || quiz.showSpellingHint || quiz.hasSubmittedCurrent) {
                            Text("提示：\(hint)")
                                .font(LFFont.footnote(scale: scale))
                                .foregroundStyle(LFColor.textTertiary)
                        }
                    }

                    // Interaction area
                    if q.type.isTypingQuestion {
                        typingArea(q)
                    } else {
                        optionsArea(q)
                    }

                    // Instant Feedback & Explanation
                    if quiz.hasSubmittedCurrent {
                        Divider().overlay(LFColor.borderSubtle)
                        feedbackSection(q)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
                    }
                }
                .lfCard(padding: LFSpacing.xxxl, cornerRadius: LFRadius.xl, elevation: .e1)
                .frame(maxWidth: LFSpacing.focusCardMaxWidth)
            }
            .padding(.horizontal, LFSpacing.xxl)
            .padding(.vertical, LFSpacing.xxl)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            if q.type.isTypingQuestion { typingFocused = true }
        }
        .onChange(of: quiz.currentIndex) { _, _ in
            if quiz.currentQuestion?.type.isTypingQuestion == true {
                typingFocused = true
            }
        }
    }

    private func optionsArea(_ q: AIQuizQuestion) -> some View {
        VStack(spacing: LFSpacing.sm) {
            ForEach(Array(q.options.enumerated()), id: \.offset) { idx, option in
                let isSelected = quiz.selectedOptionIndex == idx
                let isCorrectOpt = idx == q.correctIndex
                let borderColor: Color = {
                    guard quiz.hasSubmittedCurrent else {
                        return isSelected ? LFColor.accent : LFColor.borderDefault
                    }
                    if isCorrectOpt { return LFColor.success }
                    if isSelected && !isCorrectOpt { return LFColor.danger }
                    return LFColor.borderSubtle
                }()
                let bgColor: Color = {
                    guard quiz.hasSubmittedCurrent else {
                        return isSelected ? LFColor.accentSoft : LFColor.surface
                    }
                    if isCorrectOpt { return LFColor.successSoft }
                    if isSelected && !isCorrectOpt { return LFColor.dangerSoft }
                    return LFColor.surface
                }()

                Button {
                    withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                        quiz.submitChoice(idx)
                    }
                } label: {
                    HStack(spacing: LFSpacing.md) {
                        LFKeycap(text: "\(idx + 1)")
                        Text(option)
                            .font(LFFont.body(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        if quiz.hasSubmittedCurrent {
                            if isCorrectOpt {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(LFColor.success)
                            } else if isSelected {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(LFColor.danger)
                            }
                        }
                    }
                    .padding(.horizontal, LFSpacing.lg)
                    .padding(.vertical, LFSpacing.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(bgColor)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                            .stroke(borderColor, lineWidth: quiz.hasSubmittedCurrent && (isCorrectOpt || isSelected) ? 1.5 : 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(quiz.hasSubmittedCurrent)
                .keyboardShortcut(KeyEquivalent(Character("\(idx + 1)")), modifiers: [])
            }
        }
    }

    private func typingArea(_ q: AIQuizQuestion) -> some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            HStack(spacing: LFSpacing.sm) {
                TextField("输入横线处的英文单词，回车提交…", text: $quiz.typedAnswer)
                    .textFieldStyle(.plain)
                    .font(LFFont.title3(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                    .focused($typingFocused)
                    .disabled(quiz.hasSubmittedCurrent)
                    .onSubmit {
                        if !quiz.hasSubmittedCurrent {
                            withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                                quiz.submitTyping()
                            }
                        }
                    }
                    .padding(.horizontal, LFSpacing.md)
                    .frame(height: 44)
                    .background(LFColor.fill)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                            .stroke(quiz.hasSubmittedCurrent
                                    ? (quiz.isCurrentCorrect ? LFColor.success : LFColor.danger)
                                    : LFColor.borderDefault, lineWidth: 1.5)
                    )

                if !quiz.hasSubmittedCurrent {
                    Button("提交") {
                        withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                            quiz.submitTyping()
                        }
                    }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .large))
                    .disabled(quiz.typedAnswer.trimmed.isEmpty)
                }
            }

            if !quiz.hasSubmittedCurrent {
                HStack(spacing: LFSpacing.md) {
                    if !quiz.showSpellingHint {
                        Button("查看提示") {
                            quiz.showSpellingHint = true
                        }
                        .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                    }
                    Button("不会，看答案") {
                        withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                            quiz.skipCurrentAsWrong()
                        }
                    }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                    Spacer()
                }
            }
        }
    }

    private func feedbackSection(_ q: AIQuizQuestion) -> some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            HStack(spacing: LFSpacing.sm) {
                Image(systemName: quiz.isCurrentCorrect ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(quiz.isCurrentCorrect ? LFColor.success : LFColor.danger)
                Text(quiz.isCurrentCorrect ? "回答正确！" : "答错了 · 正确答案：\(q.expectedAnswer)")
                    .font(LFFont.callout(scale: scale, weight: .semibold))
                    .foregroundStyle(quiz.isCurrentCorrect ? LFColor.success : LFColor.danger)
                Spacer()
                Button {
                    appModel.presentAIAssistant(task: .wordExplanation, input: q.word, context: q.explanation)
                } label: {
                    Label("深入讲解", systemImage: "sparkles")
                }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            }

            Text(q.explanation)
                .font(LFFont.body(scale: scale))
                .foregroundStyle(LFColor.textPrimary)
                .lfBodyLineSpacing()
                .textSelection(.enabled)

            HStack {
                Spacer()
                Button {
                    withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                        quiz.nextQuestion()
                    }
                } label: {
                    HStack(spacing: LFSpacing.sm) {
                        Text(quiz.currentIndex + 1 < quiz.questions.count ? "下一题" : "查看测验总结")
                        LFKeycap(text: "↩", onAccent: true)
                    }
                }
                .buttonStyle(LFButtonStyle(variant: .primary, size: .large))
                .keyboardShortcut(.return, modifiers: [])
            }
        }
    }

    private func highlightedSentenceText(_ sentence: String, targetWord: String, revealWord: Bool) -> Text {
        if sentence.contains("____") {
            let parts = sentence.components(separatedBy: "____")
            var combined = Text("")
            for (i, part) in parts.enumerated() {
                combined = combined + Text(part).foregroundStyle(LFColor.textPrimary)
                if i < parts.count - 1 {
                    let fill = revealWord ? " \(targetWord) " : " ______ "
                    combined = combined + Text(fill)
                        .foregroundStyle(revealWord ? LFColor.success : LFColor.accent)
                        .bold()
                }
            }
            return combined
        }
        return Text(sentence).foregroundStyle(LFColor.textPrimary)
    }

    // MARK: - Summary View

    private var summaryView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LFSpacing.xxl) {
                HStack(alignment: .center, spacing: LFSpacing.xxl) {
                    LFProgressRing(
                        progress: quiz.accuracyFraction,
                        size: 92,
                        lineWidth: 9,
                        tint: quiz.accuracyFraction >= 0.8 ? LFColor.success : LFColor.accent,
                        label: "\(quiz.correctCount)/\(quiz.results.count)",
                        isComplete: quiz.wrongRecords.isEmpty
                    )

                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        Text(quiz.wrongRecords.isEmpty ? "全对通关，掌握很稳！" : "本组强化测验完成")
                            .font(LFFont.title1(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                        Text(String(format: "正确率 %.0f%%（答对 %d 题，错题 %d 题）· 引擎：%@",
                                    quiz.accuracyFraction * 100, quiz.correctCount, quiz.wrongRecords.count, quiz.engineLabel))
                            .font(LFFont.callout(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                    }
                    Spacer()
                }
                .lfCard(padding: LFSpacing.xxl, cornerRadius: LFRadius.xl, elevation: .e1)

                // Action Buttons
                HStack(spacing: LFSpacing.md) {
                    if !quiz.wrongRecords.isEmpty {
                        Button {
                            quiz.retryMistakes()
                        } label: {
                            Label("错题立即重练（\(quiz.wrongRecords.count)）", systemImage: "arrow.counterclockwise")
                        }
                        .buttonStyle(LFButtonStyle(variant: .primary, size: .large))

                        Button {
                            Task { await quiz.reinforceMistakesInFSRS(appModel: appModel) }
                        } label: {
                            Label(quiz.mistakesReinforced ? "已加入今日优先复习" : "错词加入今日优先复习",
                                  systemImage: quiz.mistakesReinforced ? "checkmark.circle.fill" : "clock.arrow.circlepath")
                        }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .large))
                        .disabled(quiz.mistakesReinforced || quiz.isReinforcing)
                    }

                    Button {
                        quiz.start(appModel: appModel)
                    } label: {
                        Label("再来一组新题", systemImage: "sparkles")
                    }
                    .buttonStyle(LFButtonStyle(variant: quiz.wrongRecords.isEmpty ? .primary : .secondary, size: .large))

                    Button("返回学习页") {
                        quiz.reset()
                    }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .large))
                    Spacer()
                }

                // Wrong words review list
                if !quiz.wrongRecords.isEmpty {
                    VStack(alignment: .leading, spacing: LFSpacing.md) {
                        LFSectionHeader(title: "错题回顾", count: quiz.wrongRecords.count)
                        ForEach(quiz.wrongRecords) { record in
                            VStack(alignment: .leading, spacing: LFSpacing.sm) {
                                HStack(spacing: LFSpacing.sm) {
                                    Text(record.question.word)
                                        .font(LFFont.title3(scale: scale))
                                        .foregroundStyle(LFColor.textPrimary)
                                    LFBadge(style: .custom(text: record.question.type.title, color: LFColor.accent))
                                    Spacer()
                                    Text("你的选择：\(record.userAnswer)")
                                        .font(LFFont.caption(scale: scale, weight: .medium))
                                        .foregroundStyle(LFColor.danger)
                                    LFIconButton(systemImage: "speaker.wave.2", tooltip: "发音", iconSize: 13) {
                                        appModel.speech.speak(text: record.question.word, language: "en", accent: "us")
                                    }
                                    Button("AI 讲解") {
                                        appModel.presentAIAssistant(task: .wordExplanation, input: record.question.word, context: record.question.explanation)
                                    }
                                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                                }
                                if let s = record.question.sentence {
                                    Text(s.replacingOccurrences(of: "____", with: record.question.word))
                                        .font(LFFont.callout(scale: scale))
                                        .foregroundStyle(LFColor.textSecondary)
                                }
                                Text("正确答案：\(record.question.expectedAnswer) · \(record.question.explanation)")
                                    .font(LFFont.footnote(scale: scale))
                                    .foregroundStyle(LFColor.textPrimary)
                                    .lfBodyLineSpacing()
                            }
                            .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e0)
                        }
                    }
                }
            }
            .padding(.horizontal, LFSpacing.xxxl)
            .padding(.vertical, LFSpacing.xxl)
            .frame(maxWidth: LFSpacing.dashboardMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}
