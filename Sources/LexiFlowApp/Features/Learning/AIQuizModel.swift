import Foundation
import LexiFlowCore

struct AIQuizAnswerRecord: Identifiable, Equatable {
    let id: String
    let question: AIQuizQuestion
    let userAnswer: String
    let isCorrect: Bool
}

/// 独立隔离的 AI 强化测验状态模型（零触发 AppModel 全局重绘）。
/// 优先使用当前已启用的 AI 引擎（内置 0.6B Metal / Ollama / OpenAI / Anthropic）结合本地词典释义出题；
/// 单题解析异常时自动无感切换词典保底题，确保绝不中断训练。
@MainActor
final class AIQuizModel: ObservableObject {
    @Published var scope: AIQuizWordScope = .recentLearned
    @Published var questionType: AIQuizQuestionType = .mixed
    @Published var questionCount: Int = 5

    @Published var isActive = false
    @Published var isGenerating = false
    @Published var generationProgressText = ""
    @Published var generationFraction: Double = 0

    @Published var questions: [AIQuizQuestion] = []
    @Published var currentIndex = 0
    @Published var selectedOptionIndex: Int?
    @Published var typedAnswer = ""
    @Published var showSpellingHint = false
    @Published var hasSubmittedCurrent = false
    @Published var isCurrentCorrect = false
    @Published var results: [AIQuizAnswerRecord] = []
    @Published var isFinished = false
    @Published var errorMessage: String?
    @Published var engineLabel = ""
    @Published var fallbackNote: String?
    @Published var mistakesReinforced = false
    @Published var isReinforcing = false

    private var generationTask: Task<Void, Never>?

    var currentQuestion: AIQuizQuestion? {
        guard currentIndex >= 0 && currentIndex < questions.count else { return nil }
        return questions[currentIndex]
    }

    var correctCount: Int {
        results.filter(\.isCorrect).count
    }

    var wrongRecords: [AIQuizAnswerRecord] {
        results.filter { !$0.isCorrect }
    }

    var accuracyFraction: Double {
        guard !results.isEmpty else { return 0 }
        return Double(correctCount) / Double(results.count)
    }

    var progressFraction: Double {
        guard !questions.isEmpty else { return 0 }
        let done = hasSubmittedCurrent ? currentIndex + 1 : currentIndex
        return min(1.0, Double(done) / Double(questions.count))
    }

    var progressText: String {
        guard !questions.isEmpty else { return "0/0" }
        return "\(min(currentIndex + 1, questions.count))/\(questions.count)"
    }

    func reset() {
        generationTask?.cancel()
        generationTask = nil
        isActive = false
        isGenerating = false
        generationProgressText = ""
        generationFraction = 0
        questions = []
        currentIndex = 0
        selectedOptionIndex = nil
        typedAnswer = ""
        showSpellingHint = false
        hasSubmittedCurrent = false
        isCurrentCorrect = false
        results = []
        isFinished = false
        errorMessage = nil
        fallbackNote = nil
        mistakesReinforced = false
        isReinforcing = false
    }

    func cancelGeneration() {
        generationTask?.cancel()
        generationTask = nil
        isGenerating = false
        if questions.isEmpty {
            isActive = false
        }
    }

    /// 发起一组基于最近学习单词的 AI 强化测验。
    func start(appModel: AppModel) {
        generationTask?.cancel()
        errorMessage = nil
        fallbackNote = nil
        questions = []
        results = []
        currentIndex = 0
        selectedOptionIndex = nil
        typedAnswer = ""
        showSpellingHint = false
        hasSubmittedCurrent = false
        isCurrentCorrect = false
        isFinished = false
        mistakesReinforced = false

        guard let userStore = appModel.userStore, let dictStore = appModel.dictionaryStore else {
            errorMessage = "词库尚未加载完成，请稍后重试。"
            return
        }

        let targetScope = scope
        let targetType = questionType
        let targetCount = questionCount
        let prefs = appModel.prefs
        let ai = appModel.ai
        let provider = ai.providerKind(from: prefs)
        let aiReady = ai.isReady(prefs: prefs)
        let embeddedURL = provider == .embedded ? ai.localModelManager.installedModelURL : nil
        let remoteConfig = (aiReady && provider != .embedded) ? ai.buildConfig(from: prefs) : nil

        engineLabel = aiReady ? "\(provider.title) · \(ai.activeModelName(from: prefs))" : "本地词典出题"
        isActive = true
        isGenerating = true
        generationFraction = 0.05
        generationProgressText = "正在从生词本抽取「\(targetScope.title)」…"

        generationTask = Task { [weak self] in
            guard let self else { return }
            do {
                var picked = try await userStore.fetchRecentLearnedVocab(scope: targetScope, limit: max(targetCount, 12))
                if picked.isEmpty && targetScope != .recentLearned {
                    picked = try await userStore.fetchRecentLearnedVocab(scope: .recentLearned, limit: max(targetCount, 12))
                    if !picked.isEmpty {
                        self.fallbackNote = "「\(targetScope.title)」暂无足够词条，已自动从最近学习的生词中抽题。"
                    }
                }
                guard !picked.isEmpty else {
                    self.isGenerating = false
                    self.isActive = false
                    self.errorMessage = "生词本暂无可出题的单词，请先在翻译中心或划词浮窗收藏几个单词。"
                    return
                }

                // 查本地词典锚定真实释义、例句和近义词（既防小模型幻觉，也用作干扰池）
                var seeds: [AIQuizSeedWord] = []
                for item in picked {
                    if Task.isCancelled { return }
                    let lookup = await dictStore.lookup(item.word)
                    let entry = lookup.entry
                    let def = entry?.definitionZH?.trimmed ?? ""
                    let ex = entry?.examples.first?.en
                    let syns = entry?.relations.filter { $0.type == .synonym || $0.type == .similar }.map(\.word) ?? []
                    seeds.append(AIQuizSeedWord(
                        vocabID: item.id,
                        word: item.word,
                        phonetic: entry?.phoneticUS ?? entry?.phoneticUK ?? item.phonetic,
                        definitionZH: def.isEmpty ? (item.customNote.trimmed.isEmpty ? "暂无释义" : item.customNote.trimmed) : def,
                        exampleEN: ex,
                        synonyms: syns
                    ))
                }

                let selectedSeeds = Array(seeds.prefix(targetCount))
                let concretePool = AIQuizQuestionType.concreteTypes
                let shuffleSeedBase = Int(Date().timeIntervalSince1970)
                var generated: [AIQuizQuestion] = []

                for (idx, seed) in selectedSeeds.enumerated() {
                    if Task.isCancelled { return }
                    let qType: AIQuizQuestionType = targetType == .mixed
                        ? concretePool[idx % concretePool.count]
                        : targetType
                    self.generationFraction = Double(idx) / Double(max(1, selectedSeeds.count))
                    self.generationProgressText = aiReady
                        ? "AI 正在命制第 \(idx + 1)/\(selectedSeeds.count) 题：\(seed.word)（\(qType.title)）…"
                        : "正在生成第 \(idx + 1)/\(selectedSeeds.count) 题：\(seed.word)…"

                    var built: AIQuizQuestion?
                    if aiReady {
                        let sys = AIQuizEngine.systemPrompt(for: qType)
                        let usr = AIQuizEngine.userPrompt(for: seed, type: qType, distractorPool: seeds)
                        if let modelURL = embeddedURL {
                            var raw = ""
                            if let stream = try? await Self.collectEmbedded(engine: ai.embeddedEngine, modelURL: modelURL, system: sys, user: usr) {
                                raw = stream
                            }
                            built = AIQuizEngine.parseAIResponse(raw, seed: seed, type: qType, distractorPool: seeds, shuffleSeed: shuffleSeedBase + idx)
                        } else if let cfg = remoteConfig {
                            if let raw = try? await AIClient(config: cfg).complete(system: sys, user: usr, maxTokens: 320) {
                                built = AIQuizEngine.parseAIResponse(raw, seed: seed, type: qType, distractorPool: seeds, shuffleSeed: shuffleSeedBase + idx)
                            }
                        }
                    }

                    let finalQuestion = built ?? AIQuizEngine.fallbackQuestion(
                        for: seed,
                        type: qType,
                        distractorPool: seeds,
                        shuffleSeed: shuffleSeedBase + idx
                    )
                    generated.append(finalQuestion)
                }

                if Task.isCancelled { return }
                self.generationFraction = 1.0
                self.questions = generated
                self.currentIndex = 0
                self.isGenerating = false
                if provider == .embedded {
                    ai.isEmbeddedModelLoaded = await ai.embeddedEngine.isLoaded
                }
            } catch {
                if Task.isCancelled { return }
                self.isGenerating = false
                self.isActive = false
                self.errorMessage = "生成测验失败：\(error.localizedDescription)"
            }
        }
    }

    private static func collectEmbedded(engine: EmbeddedLLMEngine,
                                        modelURL: URL,
                                        system: String,
                                        user: String) async throws -> String {
        var out = ""
        for try await chunk in await engine.stream(modelURL: modelURL, system: system, user: user, maxTokens: 300, greedy: false) {
            if Task.isCancelled { break }
            out += chunk
        }
        return out
    }

    // MARK: - Answering

    func submitChoice(_ index: Int) {
        guard let q = currentQuestion, !hasSubmittedCurrent,
              index >= 0 && index < q.options.count else { return }
        selectedOptionIndex = index
        let correct = (index == q.correctIndex)
        isCurrentCorrect = correct
        hasSubmittedCurrent = true
        results.append(AIQuizAnswerRecord(
            id: q.id,
            question: q,
            userAnswer: q.options[index],
            isCorrect: correct
        ))
    }

    func submitTyping() {
        guard let q = currentQuestion, !hasSubmittedCurrent else { return }
        let input = typedAnswer.trimmed
        guard !input.isEmpty else { return }
        let correct = q.isTypingCorrect(input)
        isCurrentCorrect = correct
        hasSubmittedCurrent = true
        results.append(AIQuizAnswerRecord(
            id: q.id,
            question: q,
            userAnswer: input,
            isCorrect: correct
        ))
    }

    func skipCurrentAsWrong() {
        guard let q = currentQuestion, !hasSubmittedCurrent else { return }
        isCurrentCorrect = false
        hasSubmittedCurrent = true
        results.append(AIQuizAnswerRecord(
            id: q.id,
            question: q,
            userAnswer: "（未作答）",
            isCorrect: false
        ))
    }

    func nextQuestion() {
        guard hasSubmittedCurrent else { return }
        if currentIndex + 1 < questions.count {
            currentIndex += 1
            selectedOptionIndex = nil
            typedAnswer = ""
            showSpellingHint = false
            hasSubmittedCurrent = false
            isCurrentCorrect = false
        } else {
            isFinished = true
        }
    }

    /// 错题立即重练（不需重新调 AI，直接针对错题二次巩固）。
    func retryMistakes() {
        let missed = wrongRecords.map(\.question)
        guard !missed.isEmpty else { return }
        questions = missed
        results = []
        currentIndex = 0
        selectedOptionIndex = nil
        typedAnswer = ""
        showSpellingHint = false
        hasSubmittedCurrent = false
        isCurrentCorrect = false
        isFinished = false
        mistakesReinforced = false
    }

    /// 将本次错题写入 FSRS（记一次重来评分），确保下次复习优先出现。
    func reinforceMistakesInFSRS(appModel: AppModel) async {
        guard let store = appModel.userStore, !mistakesReinforced else { return }
        let wrongIDs = Array(Set(wrongRecords.map(\.question.vocabID)))
        guard !wrongIDs.isEmpty else { return }
        isReinforcing = true
        defer { isReinforcing = false }
        let now = Date()
        for id in wrongIDs {
            _ = try? await store.applyReview(vocabID: id, rating: .again, mode: .choice, now: now, config: appModel.prefs.schedulerConfig)
        }
        mistakesReinforced = true
        await appModel.refreshStats()
        appModel.showToast("已将 \(wrongIDs.count) 个错词加入今日优先复习队列")
    }
}
