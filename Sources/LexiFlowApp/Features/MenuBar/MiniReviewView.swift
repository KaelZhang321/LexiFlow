import SwiftUI
import AppKit
import LexiFlowCore

extension Notification.Name {
    static let lexiflowClosePopover = Notification.Name("com.lexiflow.popover.close")
}

struct MiniReviewView: View {
    @EnvironmentObject var session: ReviewSessionModel
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header
            if session.isActive {
                LFProgressBar(progress: session.progressFraction, height: 4)
            } else {
                Divider().overlay(LFColor.borderSubtle)
            }

            ScrollView {
                content
                    .padding(LFSpacing.lg)
            }
            .frame(maxHeight: 400)

            Divider().overlay(LFColor.borderSubtle)
            footerBar
        }
        .frame(width: LFSpacing.popoverWidth)
        .background(LFColor.bgWindow)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: LFSpacing.sm) {
            Image(systemName: "graduationcap.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(LFColor.accent)
            Text("迷你复习")
                .font(LFFont.title3(scale: scale))
                .foregroundStyle(LFColor.textPrimary)
            Spacer()
            if session.isActive {
                Text(session.progressText)
                    .font(LFFont.caption(scale: scale, weight: .semibold).monospacedDigit())
                    .foregroundStyle(LFColor.textSecondary)
            }
        }
        .padding(.horizontal, LFSpacing.lg)
        .frame(height: 42)
        .background(LFColor.surface)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if let card = session.currentCard {
            activeCard(card)
        } else if session.isBusy {
            VStack(alignment: .leading, spacing: LFSpacing.sm) {
                LFSkeletonBlock(width: 140, height: 24)
                LFSkeletonBlock(width: 240, height: 14)
            }
            .padding(.vertical, LFSpacing.xl)
        } else if session.justFinished {
            VStack(spacing: LFSpacing.md) {
                LFProgressRing(progress: 1.0, size: 56, lineWidth: 5, tint: LFColor.success, isComplete: true)
                Text("今天的复习完成了")
                    .font(LFFont.title3(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                Text("去读点什么吧，保持好节奏。")
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                Button("打开 LexiFlow") {
                    appModel.openMainWindow(section: .today)
                    NotificationCenter.default.post(name: .lexiflowClosePopover, object: nil)
                }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, LFSpacing.xl)
        } else {
            VStack(spacing: LFSpacing.md) {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(LFColor.success)
                Text("今天没有待复习的词")
                    .font(LFFont.title3(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                Text(appModel.stats.totalVocab > 0 ? "已收藏 \(appModel.stats.totalVocab) 个词，到期卡片会自动出现在这里。" : "按 ⌥D 划词收藏生词，开始你的第一组复习。")
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: LFSpacing.sm) {
                    Button("打开主窗口") {
                        appModel.openMainWindow(section: .today)
                        NotificationCenter.default.post(name: .lexiflowClosePopover, object: nil)
                    }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .small))
                    Button("刷新") {
                        Task { await session.start(newSession: true) }
                    }
                    .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, LFSpacing.lg)
        }

        if let error = session.errorMessage {
            LFInlineError(message: error, isWarning: true)
                .padding(.top, LFSpacing.sm)
        }
    }

    // MARK: - Active Card

    private func activeCard(_ card: DueCard) -> some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            HStack(spacing: 6) {
                MetaChip(text: session.mode.title)
                if card.isNew {
                    LFBadge(style: .custom(text: "新词", color: LFColor.info))
                }
                Spacer()
                LFIconButton(systemImage: "speaker.wave.2.fill", tooltip: "朗读发音", tint: LFColor.accent, size: 26, iconSize: 12) {
                    appModel.speech.speak(text: card.word, language: "en", accent: "us")
                }
            }

            if session.mode == .cloze, let cloze = session.clozeResult(for: card), cloze.didReplace {
                Text(cloze.blankedSentence)
                    .font(LFFont.body(scale: scale, serif: true))
                    .foregroundStyle(LFColor.textPrimary)
                    .lfBodyLineSpacing()
                    .lineLimit(4)
                if session.showAnswer {
                    Divider().overlay(LFColor.borderSubtle)
                    Text(cloze.answer)
                        .font(LFFont.wordMedium(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                    revealedDetails(card)
                }
            } else if session.mode.requiresTyping && !session.showAnswer {
                TypedRecallInput(
                    card: card,
                    mode: session.mode,
                    onSpeak: { appModel.speech.speak(text: card.word, language: "en", accent: "us") },
                    onCorrect: { session.reveal() }
                )
                .id(card.id)
            } else if session.mode == .choice && !session.showAnswer {
                ChoiceRecallView(
                    card: card,
                    options: session.choiceOptions(for: card),
                    compact: true,
                    onCorrect: { session.reveal() }
                )
                .id(card.id)
            } else {
                VStack(spacing: 6) {
                    Text(card.word)
                        .font(LFFont.wordMedium(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .textSelection(.enabled)
                    if let phonetic = card.phonetic, !phonetic.isEmpty {
                        Text("/\(phonetic)/")
                            .font(LFFont.footnote(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                    }
                    if let context = card.contexts.first, !session.showAnswer {
                        Text(context.sentence)
                            .font(LFFont.callout(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    }
                }
                .padding(.vertical, LFSpacing.sm)

                if session.showAnswer {
                    Divider().overlay(LFColor.borderSubtle)
                    revealedDetails(card)
                }
            }

            if !session.showAnswer {
                Button {
                    withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                        session.reveal()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("显示答案")
                        LFKeycap(text: "Space", onAccent: true)
                    }
                }
                .buttonStyle(LFButtonStyle(variant: .primary, size: .large, fullWidth: true))
                .keyboardShortcut(.space, modifiers: [])
            } else {
                VStack(spacing: LFSpacing.sm) {
                    LFRatingBar(
                        intervals: session.intervals,
                        compact: true,
                        isBusy: session.isBusy
                    ) { rating in
                        Task {
                            await session.rate(rating)
                            await appModel.refreshStats()
                        }
                    }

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

    @ViewBuilder
    private func revealedDetails(_ card: DueCard) -> some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            if let preview = card.definitionPreview, !preview.isEmpty {
                let groups = DictionaryDefinitionFormatter.parseChinese(preview)
                if !groups.isEmpty {
                    DefinitionListView(groups: Array(groups.prefix(3)), compact: true, maxSensesPerGroup: 3)
                } else {
                    Text(preview)
                        .font(LFFont.callout(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                        .lineLimit(4)
                }
            }
            if let entry = session.currentEntry, !entry.relations.isEmpty {
                LFRelationGrid(
                    relations: Array(entry.relations.prefix(6)),
                    glosses: session.currentRelationGlosses,
                    compact: true
                )
            }
            Button("在主窗口查看完整详解 ›") {
                appModel.lookupRelatedWord(card.word)
                appModel.openMainWindow(section: .translate)
                NotificationCenter.default.post(name: .lexiflowClosePopover, object: nil)
            }
            .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
        }
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack {
            Button("打开主窗口") {
                appModel.openMainWindow(section: .learning)
                NotificationCenter.default.post(name: .lexiflowClosePopover, object: nil)
            }
            .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))

            Button("设置") {
                appModel.openMainWindow()
                appModel.openSettings()
                NotificationCenter.default.post(name: .lexiflowClosePopover, object: nil)
            }
            .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))

            Spacer()

            Button("退出") {
                NSApp.terminate(nil)
            }
            .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
        }
        .padding(.horizontal, LFSpacing.md)
        .frame(height: 36)
        .background(LFColor.surface)
    }
}
