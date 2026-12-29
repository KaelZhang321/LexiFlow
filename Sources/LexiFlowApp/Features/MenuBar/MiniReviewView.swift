import SwiftUI
import LexiFlowCore

extension Notification.Name {
    static let lexiflowClosePopover = Notification.Name("com.lexiflow.popover.close")
}

struct MiniReviewView: View {
    @EnvironmentObject var session: ReviewSessionModel
    @EnvironmentObject var appModel: AppModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.separator)
            content
                .padding(14)
        }
        .frame(width: Theme.popoverWidth)
        .background(Theme.windowBackground)
        .toastOverlay(appModel.toast)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "graduationcap.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text("迷你复习")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            if case .trial(let days) = appModel.trialState {
                Text("试用 \(days) 天")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Theme.fill)
                    .clipShape(Capsule())
            }
            Spacer(minLength: 4)
            if session.isActive {
                Text(session.progressText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
            }
            Button("主窗口") {
                appModel.openMainWindow(section: .learning)
                NotificationCenter.default.post(name: .lexiflowClosePopover, object: nil)
            }
            .buttonStyle(GhostButtonStyle())
            .accessibilityLabel("打开主窗口学习页")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var content: some View {
        if let card = session.currentCard {
            activeCard(card)
        } else if session.isBusy {
            VStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在加载…")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 30)
        } else if session.justFinished {
            VStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(Theme.success)
                Text("今天的复习完成了")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("去读点什么吧")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                Button("打开主窗口") {
                    appModel.openMainWindow(section: .today)
                    NotificationCenter.default.post(name: .lexiflowClosePopover, object: nil)
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "leaf")
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.success)
                Text("今天没有待复习的词")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(appModel.stats.totalVocab > 0 ? "已收藏 \(appModel.stats.totalVocab) 个词，按计划到期的词会出现在这里。" : "先选中文字按 ⌥D 划词并收藏，开始你的第一条词汇。")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("打开主窗口") {
                        appModel.openMainWindow(section: .today)
                        NotificationCenter.default.post(name: .lexiflowClosePopover, object: nil)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Button("刷新") {
                        Task { await session.start(newSession: true) }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }

        if let error = session.errorMessage {
            ErrorBanner(message: error)
                .padding(.top, 8)
        }
    }

    private func activeCard(_ card: DueCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(session.mode.title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Theme.fill)
                    .clipShape(Capsule())
                if card.isNew {
                    Text("新词")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.accentSoft)
                        .clipShape(Capsule())
                }
                if card.lookupCount > 0 {
                    Text("查到 \(card.lookupCount) 次")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
            }

            if session.mode == .cloze, let cloze = session.clozeResult(for: card), cloze.didReplace {
                Text(cloze.blankedSentence)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if session.showAnswer {
                    Divider()
                    Text(cloze.answer)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    revealedDetails(card)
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
                    Text(card.word)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .textSelection(.enabled)
                    revealedDetails(card)
                }
            } else if session.mode == .choice {
                if !session.showAnswer {
                    ChoiceRecallView(
                        card: card,
                        options: session.choiceOptions(for: card),
                        compact: true,
                        onCorrect: { session.reveal() }
                    )
                    .id(card.id)
                } else {
                    Text(card.word)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .textSelection(.enabled)
                    revealedDetails(card)
                }
            } else if session.mode == .speaking {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(card.word)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .textSelection(.enabled)
                    Button {
                        appModel.speech.speak(text: card.word, language: "en", accent: "us")
                    } label: {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(GhostButtonStyle())
                    .accessibilityLabel("朗读单词")
                }
                if let context = card.contexts.first {
                    Text(context.sentence)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if session.showAnswer {
                    revealedDetails(card)
                } else {
                    Text("大声朗读并尝试造句，再显示答案")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 2)
                }
            } else {
                Text(card.word)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
                if let phonetic = card.phonetic, !phonetic.isEmpty {
                    Text(phonetic)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                }
                if session.showAnswer {
                    revealedDetails(card)
                } else {
                    Text("先在心里回忆它的意思，再显示答案")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 2)
                }
            }

            if !session.showAnswer {
                Button {
                    session.reveal()
                } label: {
                    Text("显示答案  (Space)")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle(fullWidth: true))
                .keyboardShortcut(.space, modifiers: [])
            } else {
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach(ReviewRating.allCases, id: \.self) { rating in
                            Button {
                                Task { await session.rate(rating) }
                            } label: {
                                VStack(spacing: 2) {
                                    Text(rating.label)
                                        .font(.system(size: 12, weight: .semibold))
                                    if let interval = session.intervals[rating], !interval.isEmpty {
                                        Text(interval)
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(Theme.ratingTint(rating))
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Theme.ratingColor(rating).opacity(0.35), lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                            .disabled(session.isBusy)
                            .keyboardShortcut(KeyEquivalent(Character(String(rating.rawValue))), modifiers: [])
                            .accessibilityLabel("\(rating.label)，间隔 \(session.intervals[rating] ?? "")")
                        }
                    }
                    if session.canUndo {
                        Button("撤销上一次评分 (⌘Z)") {
                            Task { await session.undo() }
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func revealedDetails(_ card: DueCard) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let preview = card.definitionPreview, !preview.isEmpty {
                let groups = DictionaryDefinitionFormatter.parseChinese(preview)
                if !groups.isEmpty {
                    DefinitionListView(groups: Array(groups.prefix(3)), compact: true, maxSensesPerGroup: 3)
                } else {
                    Text(preview)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let context = card.contexts.first {
                VStack(alignment: .leading, spacing: 3) {
                    Text(context.sentence)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    if let app = context.sourceApp, !app.isEmpty {
                        Text("来自 \(app)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.fill.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
        }
    }
}
