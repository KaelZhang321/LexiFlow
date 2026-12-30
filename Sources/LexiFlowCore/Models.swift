import Foundation

// MARK: - Localization / Language

public struct LanguagePair: Hashable, Sendable, Codable {
    public var source: String   // BCP-47, e.g. "en", "zh-Hans"
    public var target: String

    public init(source: String, target: String) {
        self.source = source
        self.target = target
    }

    public static let enToZh = LanguagePair(source: "en", target: "zh-Hans")
    public static let zhToEn = LanguagePair(source: "zh-Hans", target: "en")
}

// MARK: - Capture

public enum CaptureSource: String, Sendable, Codable {
    case accessibility
    case clipboardHotkey
    case pasteboardDirect
    case ocr
    case manual
}

public struct CaptureResult: Sendable, Equatable {
    public var text: String
    public var context: String?          // 选中词时扩展得到的原句（可选）
    public var source: CaptureSource
    public var appName: String?
    public var bundleID: String?
    public var isTruncated: Bool
    public var capturedAt: Date

    public init(text: String, context: String? = nil, source: CaptureSource,
                appName: String? = nil, bundleID: String? = nil,
                isTruncated: Bool = false, capturedAt: Date = Date()) {
        self.text = text
        self.context = context
        self.source = source
        self.appName = appName
        self.bundleID = bundleID
        self.isTruncated = isTruncated
        self.capturedAt = capturedAt
    }
}

public enum CaptureError: Error, Sendable, Equatable {
    case accessibilityNotTrusted
    case secureInputBlocked
    case excludedApp(String)
    case noSelection
    case timeout
    case userCancelled
}

// MARK: - Dictionary

public struct DictionarySourceInfo: Sendable, Equatable, Codable, Identifiable {
    public var packID: String
    public var name: String
    public var license: String
    public var attribution: String
    public var version: String?

    public var id: String { packID }

    public init(packID: String, name: String, license: String, attribution: String, version: String? = nil) {
        self.packID = packID
        self.name = name
        self.license = license
        self.attribution = attribution
        self.version = version
    }
}

public struct WordRelation: Sendable, Equatable, Hashable {
    public enum RelationType: String, Sendable, Codable {
        case synonym, antonym, derived, hypernym, hyponym, similar
    }
    public var type: RelationType
    public var word: String

    public init(type: RelationType, word: String) {
        self.type = type
        self.word = word
    }
}

public struct WordCollocation: Sendable, Equatable, Hashable {
    public var posGroup: String
    public var phrase: String
    public var translation: String
    /// 语法槽位：verb_obj / adv_adj / adj_noun / prep / noun_noun / idiom / general
    public var slot: String
    /// 强度等级：1 = 核心 (●●●)，2 = 常用 (●●○)，3 = 进阶 (●○○)
    public var freqTier: Int
    /// 中文释义来源：dict / mt / ai / nil
    public var zhSource: String?
    public var exampleEN: String?
    public var exampleZH: String?

    public init(posGroup: String,
                phrase: String,
                translation: String = "",
                slot: String = "general",
                freqTier: Int = 2,
                zhSource: String? = nil,
                exampleEN: String? = nil,
                exampleZH: String? = nil) {
        self.posGroup = posGroup
        self.phrase = phrase
        self.translation = translation
        self.slot = slot
        self.freqTier = min(max(freqTier, 1), 3)
        self.zhSource = zhSource
        self.exampleEN = exampleEN
        self.exampleZH = exampleZH
    }
}

public struct WordEntry: Sendable, Equatable, Identifiable {
    public var id: String
    public var word: String
    public var normalizedWord: String
    public var language: String
    public var phoneticUS: String?
    public var phoneticUK: String?
    public var definitionZH: String?
    public var definitionEN: String?
    public var examTags: [String]
    public var collinsLevel: Int?
    public var oxford3000: Bool
    public var bncRank: Int?
    public var frqRank: Int?
    public var source: DictionarySourceInfo
    public var relations: [WordRelation]
    public var exchangeRaw: String?
    public var examples: [WordExample]
    public var collocations: [String]
    public var collocationItems: [WordCollocation]
    public var etymology: String?
    public var etymologySource: String?
    public var phoneticSource: String?
    public var dictionaryRoots: [RootAffix]

    public init(id: String, word: String, normalizedWord: String, language: String = "en",
                phoneticUS: String? = nil, phoneticUK: String? = nil,
                definitionZH: String? = nil, definitionEN: String? = nil,
                examTags: [String] = [], collinsLevel: Int? = nil,
                oxford3000: Bool = false, bncRank: Int? = nil, frqRank: Int? = nil,
                source: DictionarySourceInfo, relations: [WordRelation] = [],
                exchangeRaw: String? = nil, examples: [WordExample] = [],
                collocations: [String] = [], collocationItems: [WordCollocation] = [],
                etymology: String? = nil,
                etymologySource: String? = nil, phoneticSource: String? = nil,
                dictionaryRoots: [RootAffix] = []) {
        self.id = id
        self.word = word
        self.normalizedWord = normalizedWord
        self.language = language
        self.phoneticUS = phoneticUS
        self.phoneticUK = phoneticUK
        self.definitionZH = definitionZH
        self.definitionEN = definitionEN
        self.examTags = examTags
        self.collinsLevel = collinsLevel
        self.oxford3000 = oxford3000
        self.bncRank = bncRank
        self.frqRank = frqRank
        self.source = source
        self.relations = relations
        self.exchangeRaw = exchangeRaw
        self.examples = examples
        self.collocations = collocations
        self.collocationItems = collocationItems
        self.etymology = etymology
        self.etymologySource = etymologySource
        self.phoneticSource = phoneticSource
        self.dictionaryRoots = dictionaryRoots
    }
}

public struct WordExample: Sendable, Equatable, Identifiable, Codable {
    public var id: String
    public var en: String
    public var zh: String
    public var source: String
    public var category: String?
    public var license: String?
    public var author: String?
    public var pos: String?
    public var isAIGenerated: Bool

    public init(id: String = UUID().uuidString, en: String, zh: String,
                source: String = "tatoeba-cmn", category: String? = nil,
                license: String? = nil, author: String? = nil, pos: String? = nil,
                isAIGenerated: Bool = false) {
        self.id = id
        self.en = en
        self.zh = zh
        self.source = source
        self.category = category
        self.license = license
        self.author = author
        self.pos = pos
        self.isAIGenerated = isAIGenerated
    }
}

public struct LemmaResolution: Sendable, Equatable {
    public enum MatchMethod: String, Sendable {
        case exact, inflectedForm, caseInsensitive, none
    }
    public var originalQuery: String
    public var lemma: String?
    public var matchedBy: MatchMethod
    public var candidates: [String]

    public init(originalQuery: String, lemma: String?, matchedBy: MatchMethod, candidates: [String] = []) {
        self.originalQuery = originalQuery
        self.lemma = lemma
        self.matchedBy = matchedBy
        self.candidates = candidates
    }
}

public struct LookupOutcome: Sendable {
    public var resolution: LemmaResolution
    public var entry: WordEntry?
    public var systemDefinition: String?
    public var queryMilliseconds: Int

    public init(resolution: LemmaResolution, entry: WordEntry?, systemDefinition: String? = nil, queryMilliseconds: Int = 0) {
        self.resolution = resolution
        self.entry = entry
        self.systemDefinition = systemDefinition
        self.queryMilliseconds = queryMilliseconds
    }
}

// MARK: - Vocabulary / Learning models

public struct VocabItem: Identifiable, Equatable, Sendable {
    public var id: String
    public var word: String
    public var lemma: String
    public var normalizedLemma: String
    public var phonetic: String?
    public var customNote: String
    public var tags: [String]
    public var lookupCount: Int
    public var lastLookupAt: Date?
    public var priorityBoost: Double
    public var createdAt: Date
    public var updatedAt: Date
    public var isArchived: Bool

    public init(id: String, word: String, lemma: String, normalizedLemma: String,
                phonetic: String? = nil, customNote: String = "", tags: [String] = [],
                lookupCount: Int = 0, lastLookupAt: Date? = nil, priorityBoost: Double = 0,
                createdAt: Date = Date(), updatedAt: Date = Date(), isArchived: Bool = false) {
        self.id = id
        self.word = word
        self.lemma = lemma
        self.normalizedLemma = normalizedLemma
        self.phonetic = phonetic
        self.customNote = customNote
        self.tags = tags
        self.lookupCount = lookupCount
        self.lastLookupAt = lastLookupAt
        self.priorityBoost = priorityBoost
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isArchived = isArchived
    }
}

public struct VocabContext: Identifiable, Equatable, Sendable {
    public var id: String
    public var vocabID: String
    public var sentence: String
    public var sentenceTranslation: String?
    public var sourceApp: String?
    public var sourceBundleID: String?
    public var sourceRef: String?
    public var createdAt: Date

    public init(id: String, vocabID: String, sentence: String, sentenceTranslation: String? = nil,
                sourceApp: String? = nil, sourceBundleID: String? = nil, sourceRef: String? = nil,
                createdAt: Date = Date()) {
        self.id = id
        self.vocabID = vocabID
        self.sentence = sentence
        self.sentenceTranslation = sentenceTranslation
        self.sourceApp = sourceApp
        self.sourceBundleID = sourceBundleID
        self.sourceRef = sourceRef
        self.createdAt = createdAt
    }
}

public struct SavedSentence: Identifiable, Equatable, Sendable {
    public var id: String
    public var text: String
    public var translation: String?
    public var sourceApp: String?
    public var createdAt: Date

    public init(id: String, text: String, translation: String? = nil, sourceApp: String? = nil, createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.translation = translation
        self.sourceApp = sourceApp
        self.createdAt = createdAt
    }
}

public enum ReviewRating: Int, Sendable, CaseIterable, Codable {
    case again = 1, hard = 2, good = 3, easy = 4

    public var label: String {
        switch self {
        case .again: return "重来"
        case .hard: return "困难"
        case .good: return "良好"
        case .easy: return "掌握"
        }
    }

}

public enum ReviewMode: String, Sendable, Codable, CaseIterable {
    case flashcard
    case cloze
    case spelling
    case listening
    case speaking
    case choice

    public var title: String {
        switch self {
        case .flashcard: return "闪卡"
        case .cloze: return "填空"
        case .spelling: return "拼写"
        case .listening: return "听写"
        case .speaking: return "口语"
        case .choice: return "选择测试"
        }
    }

    public var systemImage: String {
        switch self {
        case .flashcard: return "rectangle.on.rectangle.angled"
        case .cloze: return "text.badge.plus"
        case .spelling: return "keyboard"
        case .listening: return "ear"
        case .speaking: return "mic"
        case .choice: return "list.bullet.rectangle"
        }
    }

    /// 是否需要在作答前输入/听辨单词。
    public var requiresTyping: Bool {
        self == .spelling || self == .listening
    }
}

public struct SchedulerConfig: Sendable, Equatable {
    public var desiredRetention: Double = 0.90
    public var dailyNewLimit: Int = 10
    public var dailyReviewLimit: Int = 30
    public var maximumIntervalDays: Int = 365
    public var newCardRatio: Int = 3
    public var dayBoundaryHour: Int = 4

    public init(desiredRetention: Double = 0.90, dailyNewLimit: Int = 10,
                dailyReviewLimit: Int = 30, maximumIntervalDays: Int = 365,
                newCardRatio: Int = 3, dayBoundaryHour: Int = 4) {
        self.desiredRetention = desiredRetention
        self.dailyNewLimit = dailyNewLimit
        self.dailyReviewLimit = dailyReviewLimit
        self.maximumIntervalDays = maximumIntervalDays
        self.newCardRatio = newCardRatio
        self.dayBoundaryHour = dayBoundaryHour
    }
}

public enum CardState: Int, Sendable, Codable {
    case new = 0
    case learning = 1
    case review = 2
    case relearning = 3

    public var label: String {
        switch self {
        case .new: return "新词"
        case .learning: return "学习中"
        case .review: return "复习"
        case .relearning: return "重学"
        }
    }
}

public struct CardSnapshot: Sendable, Codable, Equatable {
    public var state: Int
    public var stability: Double
    public var difficulty: Double
    public var elapsedDays: Int
    public var scheduledDays: Int
    public var reps: Int
    public var lapses: Int
    public var dueAt: Date
    public var lastReviewAt: Date?

    public init(state: Int = 0, stability: Double = 0, difficulty: Double = 0,
                elapsedDays: Int = 0, scheduledDays: Int = 0, reps: Int = 0,
                lapses: Int = 0, dueAt: Date = Date(), lastReviewAt: Date? = nil) {
        self.state = state
        self.stability = stability
        self.difficulty = difficulty
        self.elapsedDays = elapsedDays
        self.scheduledDays = scheduledDays
        self.reps = reps
        self.lapses = lapses
        self.dueAt = dueAt
        self.lastReviewAt = lastReviewAt
    }
}

public struct DueCard: Sendable, Identifiable, Equatable {
    public var id: String { vocabID }
    public var vocabID: String
    public var word: String
    public var phonetic: String?
    public var definitionPreview: String?
    public var contexts: [VocabContext]
    public var isNew: Bool
    public var dueAt: Date
    public var effectiveDueAt: Date
    public var lookupCount: Int
    public var priorityBoost: Double
    public var stateLabel: String
    public var snapshot: CardSnapshot
}

public struct ReviewOutcome: Sendable, Equatable {
    public var logID: String
    public var vocabID: String
    public var cardBefore: CardSnapshot
    public var cardAfter: CardSnapshot
    public var nextIntervalDays: Int
    public var nextDueAt: Date
    public var rating: ReviewRating
    public var mode: ReviewMode
}

public struct VocabStats: Sendable, Equatable {
    public var totalVocab: Int = 0
    public var archived: Int = 0
    public var dueReview: Int = 0
    public var newAvailable: Int = 0
    public var totalReviews: Int = 0
    public var todayReviews: Int = 0
    public var streakDays: Int = 0
    public var retentionEstimate: Double = 0
    public var contextsCount: Int = 0

    public init() {}
}

public struct DailyReviewPoint: Identifiable, Sendable, Equatable {
    public var id: String { dayKey }
    public var dayKey: String
    public var date: Date
    public var count: Int
    public var againCount: Int

    public init(dayKey: String, date: Date, count: Int, againCount: Int) {
        self.dayKey = dayKey
        self.date = date
        self.count = count
        self.againCount = againCount
    }
}

public struct VocabCardMeta: Sendable, Equatable {
    public var vocabID: String
    public var state: CardState
    public var stability: Double
    public var dueAt: Date?
    public var reps: Int
    public var lapses: Int

    public init(vocabID: String, state: CardState, stability: Double, dueAt: Date?, reps: Int = 0, lapses: Int = 0) {
        self.vocabID = vocabID
        self.state = state
        self.stability = stability
        self.dueAt = dueAt
        self.reps = reps
        self.lapses = lapses
    }

    public var isMastered: Bool {
        state == .review && stability >= 21.0
    }

    /// 4 档记忆强度（0–4），按 stability 0 / 3 / 7 / 21 天划分。
    public var strengthLevel: Int {
        if reps == 0 && stability <= 0 { return 0 }
        if stability >= 21 { return 4 }
        if stability >= 7 { return 3 }
        if stability >= 3 { return 2 }
        return 1
    }
}

public struct ReviewLogEntry: Identifiable, Sendable, Equatable {
    public var id: String
    public var vocabID: String
    public var rating: ReviewRating
    public var mode: ReviewMode
    public var scheduledDaysAfter: Int
    public var stabilityAfter: Double
    public var reviewedAt: Date

    public init(id: String, vocabID: String, rating: ReviewRating, mode: ReviewMode,
                scheduledDaysAfter: Int, stabilityAfter: Double, reviewedAt: Date) {
        self.id = id
        self.vocabID = vocabID
        self.rating = rating
        self.mode = mode
        self.scheduledDaysAfter = scheduledDaysAfter
        self.stabilityAfter = stabilityAfter
        self.reviewedAt = reviewedAt
    }
}

public struct RatingBreakdown: Sendable, Equatable {
    public var again: Int = 0
    public var hard: Int = 0
    public var good: Int = 0
    public var easy: Int = 0

    public init(again: Int = 0, hard: Int = 0, good: Int = 0, easy: Int = 0) {
        self.again = again
        self.hard = hard
        self.good = good
        self.easy = easy
    }

    public var total: Int { again + hard + good + easy }
}

public struct CardStateBreakdown: Sendable, Equatable {
    public var newCount: Int = 0
    public var learningCount: Int = 0
    public var reviewCount: Int = 0
    public var masteredCount: Int = 0

    public init(newCount: Int = 0, learningCount: Int = 0, reviewCount: Int = 0, masteredCount: Int = 0) {
        self.newCount = newCount
        self.learningCount = learningCount
        self.reviewCount = reviewCount
        self.masteredCount = masteredCount
    }

    public var total: Int { newCount + learningCount + reviewCount + masteredCount }
}

public struct SourceAppStat: Identifiable, Sendable, Equatable {
    public var id: String { appName }
    public var appName: String
    public var count: Int

    public init(appName: String, count: Int) {
        self.appName = appName
        self.count = count
    }
}

public struct HardWordStat: Identifiable, Sendable, Equatable {
    public var id: String { vocabID }
    public var vocabID: String
    public var word: String
    public var againCount: Int
    public var lastReviewAt: Date?

    public init(vocabID: String, word: String, againCount: Int, lastReviewAt: Date?) {
        self.vocabID = vocabID
        self.word = word
        self.againCount = againCount
        self.lastReviewAt = lastReviewAt
    }
}

public struct TagCount: Identifiable, Sendable, Equatable {
    public var id: String { tag }
    public var tag: String
    public var count: Int

    public init(tag: String, count: Int) {
        self.tag = tag
        self.count = count
    }
}

public struct ExtendedStats: Sendable, Equatable {
    public var ratingBreakdown: RatingBreakdown = RatingBreakdown()
    public var cardStates: CardStateBreakdown = CardStateBreakdown()
    public var topSourceApps: [SourceAppStat] = []
    public var hardestWords: [HardWordStat] = []

    public init() {}
}

// MARK: - Errors

public enum LexiError: Error, Sendable, Equatable, LocalizedError {
    case accessibilityNotTrusted
    case secureInputBlocked
    case excludedApplication(String)
    case noSelection
    case captureTimeout
    case unsupportedLanguagePair(LanguagePair)
    case languagePackMissing(LanguagePair)
    case textTooLong(characters: Int, limit: Int)
    case translationFailed(reason: String)
    case translationCancelled
    case dictionaryUnavailable
    case entryNotFound(String)
    case storageCorrupted(String)
    case storageWriteFailed(String)
    case migrationFailed(from: Int, to: Int)
    case invalidExtension(String)
    case licenseInvalid

    public var errorDescription: String? {
        switch self {
        case .accessibilityNotTrusted:
            return "需要辅助功能权限才能自动读取选中文字，可在系统设置中授权，或直接粘贴文本。"
        case .secureInputBlocked:
            return "这是安全输入字段，LexiFlow 不会读取其中的内容。"
        case .excludedApplication(let name):
            return "已跳过 \(name) 中的文本，保护您的隐私。"
        case .noSelection:
            return "没有读到选中文本，请粘贴或输入要查询的内容。"
        case .captureTimeout:
            return "读取选中文本超时，请重试或手动输入。"
        case .unsupportedLanguagePair:
            return "暂不支持该语言组合。"
        case .languagePackMissing:
            return "需要下载离线语言包后才能翻译。"
        case .textTooLong(let c, let limit):
            return "内容较长（\(c) 字符），请缩短到 \(limit) 字符以内。"
        case .translationFailed(let reason):
            return "翻译失败：\(reason)"
        case .translationCancelled:
            return "翻译已取消。"
        case .dictionaryUnavailable:
            return "本地词典暂不可用，仍可使用系统词典与翻译。"
        case .entryNotFound(let word):
            return "未找到词条：\(word)"
        case .storageCorrupted:
            return "本地数据读取异常，已保留原文件，请查看备份。"
        case .storageWriteFailed(let reason):
            return "保存失败：\(reason)"
        case .migrationFailed:
            return "数据迁移失败，已保留原数据。"
        case .invalidExtension(let reason):
            return "词库包无效：\(reason)"
        case .licenseInvalid:
            return "许可证无效或已损坏。"
        }
    }
}

// MARK: - Helpers

public enum ReviewMath {
    public static func priorityBoost(lookupCount: Int) -> Double {
        min(2.0, 0.35 * log(1.0 + Double(max(0, lookupCount))))
    }

    /// 提前到期上限 7 天（每 1 次查询提前 0.5 天）。
    public static func effectiveDue(dueAt: Date, lookupCount: Int) -> Date {
        let advanceDays = min(7.0, 0.5 * Double(max(0, lookupCount)))
        return dueAt.addingTimeInterval(-advanceDays * 86400)
    }

    /// 逻辑日（以本地时间 04:00 为日界）的起点。
    public static func logicalDayStart(for date: Date, calendar: Calendar = .current, boundaryHour: Int = 4) -> Date {
        let shifted = calendar.date(byAdding: .hour, value: -boundaryHour, to: date) ?? date
        let comps = calendar.dateComponents([.year, .month, .day], from: shifted)
        let day = calendar.date(from: comps) ?? shifted
        return calendar.date(byAdding: .hour, value: boundaryHour, to: day) ?? day
    }
}

public extension String {
    /// 词形归一化：NFC + 去首尾空白 + 折叠内部空白 + 小写。
    var normalizedWordKey: String {
        let nfc = precomposedStringWithCanonicalMapping
        let collapsed = nfc.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return collapsed.lowercased()
    }

    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
