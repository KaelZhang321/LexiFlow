import Foundation
import SwiftUI
import LexiFlowCore

@MainActor
final class ReviewSessionModel: ObservableObject {
    @Published private(set) var queue: [DueCard] = []
    @Published private(set) var total = 0
    @Published private(set) var showAnswer = false
    @Published private(set) var isActive = false
    @Published private(set) var isBusy = false
    @Published private(set) var lastOutcome: ReviewOutcome?
    @Published private(set) var lastCard: DueCard?
    @Published private(set) var lastRatedAt: Date?
    @Published private(set) var intervals: [ReviewRating: String] = [:]
    @Published private(set) var errorMessage: String?
    @Published var mode: ReviewMode = .flashcard
    @Published var justFinished = false

    private var store: UserStore?
    private var configProvider: () -> SchedulerConfig = { SchedulerConfig() }
    private let scheduler = FSRSScheduler()

    var currentCard: DueCard? { queue.first }
    var progressText: String {
        guard total > 0 else { return "" }
        let done = max(0, total - queue.count)
        return "\(min(total, done + 1)) / \(total)"
    }
    var canUndo: Bool {
        guard let ratedAt = lastRatedAt else { return false }
        return Date().timeIntervalSince(ratedAt) <= 15
    }

    func configure(store: UserStore, configProvider: @escaping () -> SchedulerConfig) {
        self.store = store
        self.configProvider = configProvider
    }

    /// 读取最新待复习队列并重置会话。
    func start(newSession: Bool = true) async {
        guard let store else { return }
        errorMessage = nil
        isBusy = true
        let config = configProvider()
        do {
            let due = try await store.fetchDueCards(now: Date(), config: config)
            queue = due
            if newSession { total = due.count }
            isActive = !due.isEmpty
            justFinished = false
            if newSession {
                showAnswer = false
                lastOutcome = nil
                lastCard = nil
                lastRatedAt = nil
            }
            refreshIntervals()
        } catch {
            errorMessage = "加载复习队列失败：\(error.localizedDescription)"
        }
        isBusy = false
    }

    /// 迷你复习打开时：若当前无队列则加载，已有会话不打断。
    func loadIfNeeded() async {
        if queue.isEmpty && !isActive {
            await start(newSession: true)
        }
    }

    func reveal() {
        showAnswer = true
    }

    func rate(_ rating: ReviewRating) async {
        guard let store, let card = currentCard, !isBusy else { return }
        isBusy = true
        errorMessage = nil
        let config = configProvider()
        do {
            let outcome = try await store.applyReview(
                vocabID: card.vocabID,
                rating: rating,
                mode: mode,
                now: Date(),
                config: config,
                scheduler: scheduler
            )
            lastOutcome = outcome
            lastCard = card
            lastRatedAt = Date()
            queue.removeFirst()
            showAnswer = false
            if queue.isEmpty {
                isActive = false
                justFinished = true
            }
            refreshIntervals()
        } catch {
            errorMessage = "保存复习结果失败：\(error.localizedDescription)"
        }
        isBusy = false
    }

    func undo() async {
        guard let store, let outcome = lastOutcome, let card = lastCard, let ratedAt = lastRatedAt,
              Date().timeIntervalSince(ratedAt) <= 15 else { return }
        do {
            try await store.undoReview(outcome, now: Date())
            queue.insert(card, at: 0)
            total = max(total, queue.count)
            isActive = true
            justFinished = false
            lastOutcome = nil
            lastCard = nil
            lastRatedAt = nil
            showAnswer = false
            refreshIntervals()
        } catch {
            errorMessage = "撤销失败：\(error.localizedDescription)"
        }
    }

    func reset() {
        queue = []
        total = 0
        isActive = false
        justFinished = false
        showAnswer = false
        lastOutcome = nil
        lastCard = nil
        lastRatedAt = nil
        intervals = [:]
        errorMessage = nil
    }

    func refreshIntervals() {
        guard let card = currentCard else {
            intervals = [:]
            return
        }
        intervals = scheduler.previewLabels(card: card.snapshot, now: Date(), config: configProvider())
    }

    /// 当前卡片用于填空模式的展示文本。
    func clozeResult(for card: DueCard) -> ClozeResult? {
        guard mode == .cloze, let sentence = card.contexts.first?.sentence else { return nil }
        return ClozeBuilder.build(sentence: sentence, word: card.word)
    }
}
