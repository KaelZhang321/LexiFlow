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
    @Published private(set) var currentEntry: WordEntry?
    @Published private(set) var currentRelationGlosses: [String: String] = [:]

    private var store: UserStore?
    private var configProvider: () -> SchedulerConfig = { SchedulerConfig() }
    private var entryProvider: (String) async -> WordEntry? = { _ in nil }
    private var glossProvider: ([String]) async -> [String: String] = { _ in [:] }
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

    func configure(store: UserStore,
                   configProvider: @escaping () -> SchedulerConfig,
                   entryProvider: @escaping (String) async -> WordEntry? = { _ in nil },
                   glossProvider: @escaping ([String]) async -> [String: String] = { _ in [:] }) {
        self.store = store
        self.configProvider = configProvider
        self.entryProvider = entryProvider
        self.glossProvider = glossProvider
    }

    /// 读取最新待复习队列并重置会话。
    func start(newSession: Bool = true) async {
        guard let store, !isBusy else { return }
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }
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
            await loadCurrentEntry()
        } catch {
            errorMessage = "加载复习队列失败：\(error.localizedDescription)"
        }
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
        defer { isBusy = false }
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
            await loadCurrentEntry()
        } catch {
            errorMessage = "保存复习结果失败：\(error.localizedDescription)"
        }
    }

    func undo() async {
        guard !isBusy, let store, let outcome = lastOutcome, let card = lastCard, let ratedAt = lastRatedAt,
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
            await loadCurrentEntry()
        } catch {
            errorMessage = "撤销失败：\(error.localizedDescription)"
        }
    }

    func reset() {
        queue = []
        currentEntry = nil
        currentRelationGlosses = [:]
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

    /// 查询当前卡片单词的词典详情与近义/反义词中文释义，并填充卡片释义预览（供选择/拼写/菜单栏复习使用）。
    private func loadCurrentEntry() async {
        guard let card = currentCard else {
            currentEntry = nil
            currentRelationGlosses = [:]
            return
        }
        let entry = await entryProvider(card.word)
        var glosses: [String: String] = [:]
        if let entry {
            let relationWords = entry.relations
                .filter { $0.type == .synonym || $0.type == .antonym }
                .map(\.word)
            if !relationWords.isEmpty {
                glosses = await glossProvider(relationWords)
            }
        }
        guard currentCard?.vocabID == card.vocabID,
              let index = queue.firstIndex(where: { $0.vocabID == card.vocabID }) else { return }
        currentEntry = entry
        currentRelationGlosses = glosses
        guard let entry else { return }
        let zh = entry.definitionZH?.trimmed ?? ""
        let en = entry.definitionEN?.trimmed ?? ""
        let preview = !zh.isEmpty ? zh : (!en.isEmpty ? en : nil)
        if let preview, !preview.isEmpty {
            queue[index].definitionPreview = preview
        }
    }

    func refreshIntervals() {
        guard let card = currentCard else {
            intervals = [:]
            return
        }
        intervals = scheduler.previewLabels(card: card.snapshot, now: Date(), config: configProvider())
    }

    /// 当前卡片用于填空模式的展示文本。
    /// 选择测试模式：当前词的正确项 + 队列中其他词 + 内置常见词补足到 4 个并打乱。
    func choiceOptions(for card: DueCard) -> [String] {
        let correct = card.word
        var options: [String] = [correct]
        var seen: Set<String> = [correct.normalizedWordKey]
        for other in queue.dropFirst() {
            let word = other.word.trimmed
            let key = word.normalizedWordKey
            guard !word.isEmpty, !seen.contains(key) else { continue }
            options.append(word)
            seen.insert(key)
            if options.count >= 4 { break }
        }
        let fallbackPool = ["analyze", "benefit", "complex", "develop", "efficient", "function",
                            "generate", "impact", "maintain", "observe", "provide", "require",
                            "structure", "theory", "vary", "adapt", "concept", "define"]
        for word in fallbackPool where options.count < 4 {
            let key = word.normalizedWordKey
            guard !seen.contains(key) else { continue }
            options.append(word)
            seen.insert(key)
        }
        return options.shuffled()
    }

    func clozeResult(for card: DueCard) -> ClozeResult? {
        guard mode == .cloze, let sentence = card.contexts.first?.sentence else { return nil }
        return ClozeBuilder.build(sentence: sentence, word: card.word)
    }
}
