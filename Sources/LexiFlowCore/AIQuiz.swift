import Foundation

/// AI 强化测验词源范围。
public enum AIQuizWordScope: String, CaseIterable, Codable, Sendable, Identifiable {
    case recentLearned
    case weakWords
    case todayAdded

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .recentLearned: return "最近学习"
        case .weakWords: return "薄弱易错词"
        case .todayAdded: return "今日生词"
        }
    }

    public var subtitle: String {
        switch self {
        case .recentLearned: return "优先抽取近期复习与新收藏的单词"
        case .weakWords: return "针对遗忘次数多、难度高的易错词"
        case .todayAdded: return "强化今天刚查过或新加入生词本的词"
        }
    }
}

/// AI 强化测验题型（支持 5 种互动题型 + 智能混合）。
public enum AIQuizQuestionType: String, CaseIterable, Codable, Sendable, Identifiable {
    case mixed
    case contextCloze
    case meaningChoice
    case synonymNuance
    case spellingFill
    case usageJudgment

    public var id: String { rawValue }

    /// 实际单题可用的 5 种具体题型。
    public static let concreteTypes: [AIQuizQuestionType] = [
        .contextCloze, .meaningChoice, .synonymNuance, .spellingFill, .usageJudgment
    ]

    public var title: String {
        switch self {
        case .mixed: return "智能混合"
        case .contextCloze: return "语境填空"
        case .meaningChoice: return "词义单选"
        case .synonymNuance: return "近义辨析"
        case .spellingFill: return "拼写填空"
        case .usageJudgment: return "用法判断"
        }
    }

    public var badgeTitle: String {
        switch self {
        case .mixed: return "混合"
        case .contextCloze: return "语境填空选词"
        case .meaningChoice: return "语境词义单选"
        case .synonymNuance: return "近义辨析选择"
        case .spellingFill: return "语境拼写填空"
        case .usageJudgment: return "用法正误判断"
        }
    }

    public var systemImage: String {
        switch self {
        case .mixed: return "sparkles"
        case .contextCloze: return "text.insert"
        case .meaningChoice: return "list.bullet.circle"
        case .synonymNuance: return "arrow.triangle.branch"
        case .spellingFill: return "keyboard"
        case .usageJudgment: return "checkmark.shield"
        }
    }

    public var isTypingQuestion: Bool {
        self == .spellingFill
    }
}

/// 传给 AI 出题引擎的本地词典锚定种子（防止小模型胡编释义）。
public struct AIQuizSeedWord: Sendable, Equatable {
    public let vocabID: String
    public let word: String
    public let phonetic: String?
    public let definitionZH: String
    public let exampleEN: String?
    public let synonyms: [String]

    public init(vocabID: String,
                word: String,
                phonetic: String? = nil,
                definitionZH: String,
                exampleEN: String? = nil,
                synonyms: [String] = []) {
        self.vocabID = vocabID
        self.word = word
        self.phonetic = phonetic
        self.definitionZH = definitionZH
        self.exampleEN = exampleEN
        self.synonyms = synonyms
    }
}

/// 单道交互测验题。
public struct AIQuizQuestion: Identifiable, Sendable, Equatable {
    public let id: String
    public let vocabID: String
    public let word: String
    public let type: AIQuizQuestionType
    public let prompt: String
    public let sentence: String?
    public let hint: String?
    public let options: [String]
    public let correctIndex: Int
    public let expectedAnswer: String
    public let explanation: String
    public let generatedByAI: Bool

    public init(id: String = UUID().uuidString,
                vocabID: String,
                word: String,
                type: AIQuizQuestionType,
                prompt: String,
                sentence: String? = nil,
                hint: String? = nil,
                options: [String] = [],
                correctIndex: Int = 0,
                expectedAnswer: String,
                explanation: String,
                generatedByAI: Bool) {
        self.id = id
        self.vocabID = vocabID
        self.word = word
        self.type = type
        self.prompt = prompt
        self.sentence = sentence
        self.hint = hint
        self.options = options
        self.correctIndex = correctIndex
        self.expectedAnswer = expectedAnswer
        self.explanation = explanation
        self.generatedByAI = generatedByAI
    }

    public func isTypingCorrect(_ userInput: String) -> Bool {
        let normalizedUser = userInput.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedAnswer = expectedAnswer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !normalizedUser.isEmpty && normalizedUser == normalizedAnswer
    }
}

/// AI 测验 Prompt 构造与健壮 JSON 解析器（针对 0.6B 小模型和云端大模型均稳定可靠）。
public enum AIQuizEngine {
    public static func systemPrompt(for type: AIQuizQuestionType) -> String {
        var prompt = """
        你是严谨的英语命题专家。请根据给定单词与参考释义命制 1 道练习题。
        硬性规则：
        1. 只输出 1 个合法 JSON 对象；禁止 Markdown、代码块、注释或任何额外文字。
        2. 英文例句自然简短（8–16 词），不出现中文注释。
        3. 中文解析不超过 60 字，严格忠实于参考释义，不编造。
        4. 所有字段名与字符串使用英文双引号；options 必须为字符串数组。
        """
        switch type {
        case .contextCloze, .mixed:
            prompt += "\n5. 语境填空题：sentence 中恰好包含一处 ____；options 必须为 4 个不同英文词；answer 必须与其中一个 option 完全一致。"
        case .meaningChoice:
            prompt += "\n5. 词义单选题：options 必须为 4 个互不相同的简体中文释义；answer 必须与其中一个 option 完全一致。"
        case .synonymNuance:
            prompt += "\n5. 近义辨析题：sentence 中恰好包含一处 ____；options 必须为 4 个不同英文词（含目标词）；answer 必须与其中一个 option 完全一致。"
        case .spellingFill:
            prompt += "\n5. 拼写填空题：sentence 中必须用 ____ 代替目标词；只需输出 sentence、hint、answer、explanation 四个字段。"
        case .usageJudgment:
            prompt += "\n5. 用法判断题：sentence 包含目标词；is_correct 只能为 true 或 false；只需输出 sentence、is_correct、explanation 三个字段。"
        }
        return prompt
    }

    public static func userPrompt(for seed: AIQuizSeedWord,
                                  type: AIQuizQuestionType,
                                  distractorPool: [AIQuizSeedWord]) -> String {
        let shortDef = compactDefinition(seed.definitionZH)
        let poolWords = distractorPool
            .map(\.word)
            .filter { $0.caseInsensitiveCompare(seed.word) != .orderedSame }
            .prefix(6)
            .joined(separator: ", ")
        let synHint = seed.synonyms.isEmpty ? "无" : seed.synonyms.prefix(4).joined(separator: ", ")

        switch type {
        case .contextCloze, .mixed:
            return """
            目标单词：\(seed.word)（参考释义：\(shortDef)）
            干扰词参考：\(poolWords.isEmpty ? "自行选择 3 个常见英文词" : poolWords)
            题型：语境填空选择。写 1 句自然英文例句，用 ____ 挖空 \(seed.word)（句中不得出现该词），给 4 个不同英文选项（其中 1 个为 \(seed.word)，其余 3 个词性相近、易混淆）。
            explanation 先给整句中文翻译，再点出搭配要点（60 字内）。
            只输出 JSON：
            {"sentence":"包含 ____ 的英文句","options":["\(seed.word)","干扰词1","干扰词2","干扰词3"],"answer":"\(seed.word)","explanation":"整句中文翻译与用法要点（60字内）"}
            """

        case .meaningChoice:
            let distractorDefs = distractorPool
                .filter { $0.word.caseInsensitiveCompare(seed.word) != .orderedSame }
                .map { compactDefinition($0.definitionZH) }
                .filter { !$0.isEmpty && $0 != shortDef }
                .prefix(3)
                .joined(separator: " | ")
            return """
            目标单词：\(seed.word)（参考释义：\(shortDef)）
            干扰释义参考：\(distractorDefs.isEmpty ? "自行编拟 3 个明显不同的中文释义" : distractorDefs)
            题型：语境词义单选。写 1 句含 \(seed.word) 的自然英文例句，给 4 个互不相同的简体中文释义选项（其中 1 个准确匹配 \(seed.word) 在句中的含义，其余 3 个为合理干扰）。
            explanation 说明句子翻译与语境线索（60 字内）。
            只输出 JSON：
            {"sentence":"包含 \(seed.word) 的英文句","options":["正确中文释义","干扰释义1","干扰释义2","干扰释义3"],"answer":"正确中文释义","explanation":"句子翻译与核心语境（60字内）"}
            """

        case .synonymNuance:
            return """
            目标单词：\(seed.word)（参考释义：\(shortDef)；近义词参考：\(synHint)）
            题型：近义辨析选择。写 1 句用 ____ 挖空的英文句（句中不得出现 \(seed.word)），只有 \(seed.word) 最贴合该语境；给 4 个英文选项，其余 3 个为容易混淆的近义或形近词。
            explanation 点明 \(seed.word) 与干扰词的语境/语气差异（60 字内）。
            只输出 JSON：
            {"sentence":"包含 ____ 的英文句","options":["\(seed.word)","易混词1","易混词2","易混词3"],"answer":"\(seed.word)","explanation":"语境与语气差异（60字内）"}
            """

        case .spellingFill:
            return """
            目标单词：\(seed.word)（参考释义：\(shortDef)）
            题型：语境拼写填空。写 1 句自然英文例句，用 ____ 代替 \(seed.word)（句中不得出现该词），让学习者根据句意与中文提示拼出目标词。
            hint 用简体中文，不得出现英文答案；explanation 给整句中文翻译及搭配记忆点（60 字内）。
            只输出 JSON：
            {"sentence":"包含 ____ 的英文句","hint":"简短中文提示（不含英文单词）","answer":"\(seed.word)","explanation":"整句中文翻译及搭配记忆点（60字内）"}
            """

        case .usageJudgment:
            return """
            目标单词：\(seed.word)（参考释义：\(shortDef)）
            题型：用法正误判断。写 1 个包含 \(seed.word) 的简短英文句子（地道正确用法，或故意用错词性/搭配），并在 is_correct 标记 true/false。
            explanation 说明原因；若错误须给出正确示范（60 字内）。
            只输出 JSON：
            {"sentence":"包含 \(seed.word) 的英文句","is_correct":true,"explanation":"说明正确或错误原因，并给出正确示范（60字内）"}
            """
        }
    }

    /// 容错解析 AI 返回的 JSON；自动去重、洗牌选项并校验答案合法性。失败返回 nil 以便上层走词典保底。
    public static func parseAIResponse(_ raw: String,
                                       seed: AIQuizSeedWord,
                                       type: AIQuizQuestionType,
                                       distractorPool: [AIQuizSeedWord],
                                       shuffleSeed: Int = 0) -> AIQuizQuestion? {
        guard let jsonString = extractJSONObject(from: raw),
              let data = jsonString.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let sentence = (obj["sentence"] as? String)?.trimmed ?? ""
        let explanation = (obj["explanation"] as? String)?.trimmed ?? ""

        switch type {
        case .usageJudgment:
            guard !sentence.isEmpty,
                  let isCorrect = parseBool(obj["is_correct"]) else { return nil }
            let options = ["用法正确", "用法有误"]
            return AIQuizQuestion(
                vocabID: seed.vocabID,
                word: seed.word,
                type: .usageJudgment,
                prompt: "判断「\(seed.word)」在下列句子中的用法是否正确：",
                sentence: sentence,
                hint: compactDefinition(seed.definitionZH),
                options: options,
                correctIndex: isCorrect ? 0 : 1,
                expectedAnswer: isCorrect ? options[0] : options[1],
                explanation: explanation.isEmpty ? "参考释义：\(compactDefinition(seed.definitionZH))" : explanation,
                generatedByAI: true
            )

        case .spellingFill:
            guard !sentence.isEmpty else { return nil }
            let masked = ensureBlank(in: sentence, word: seed.word)
            let hintText = (obj["hint"] as? String)?.trimmed
            let firstLetter = seed.word.prefix(1)
            let mergedHint = [hintText?.isEmpty == false ? hintText : compactDefinition(seed.definitionZH),
                              "首字母：\(firstLetter)…（共 \(seed.word.count) 字母）"]
                .compactMap { $0 }
                .joined(separator: " · ")
            return AIQuizQuestion(
                vocabID: seed.vocabID,
                word: seed.word,
                type: .spellingFill,
                prompt: "根据句意与提示，拼写出横线处缺失的单词：",
                sentence: masked,
                hint: mergedHint,
                options: [],
                correctIndex: 0,
                expectedAnswer: seed.word,
                explanation: explanation.isEmpty ? "\(seed.word)：\(compactDefinition(seed.definitionZH))" : explanation,
                generatedByAI: true
            )

        case .meaningChoice:
            guard !sentence.isEmpty,
                  let rawOptions = obj["options"] as? [String] else { return nil }
            let answerRaw = (obj["answer"] as? String)?.trimmed ?? ""
            var cleaned = deduplicateNonEmpty(rawOptions)
            let correctText = cleaned.first(where: { $0 == answerRaw })
                ?? cleaned.first
                ?? compactDefinition(seed.definitionZH)
            if !cleaned.contains(correctText) { cleaned.insert(correctText, at: 0) }
            // 补足到 4 个不同选项
            for d in distractorPool where cleaned.count < 4 {
                let def = compactDefinition(d.definitionZH)
                if !def.isEmpty && !cleaned.contains(def) { cleaned.append(def) }
            }
            guard cleaned.count >= 2 else { return nil }
            let finalOpts = deterministicShuffle(Array(cleaned.prefix(4)), seed: shuffleSeed ^ seed.word.hashValue)
            guard let correctIdx = finalOpts.firstIndex(of: correctText) else { return nil }
            return AIQuizQuestion(
                vocabID: seed.vocabID,
                word: seed.word,
                type: .meaningChoice,
                prompt: "选择「\(seed.word)」在下列语境中最贴切的中文释义：",
                sentence: sentence,
                hint: seed.phonetic.map { "/\($0)/" },
                options: finalOpts,
                correctIndex: correctIdx,
                expectedAnswer: correctText,
                explanation: explanation.isEmpty ? "\(seed.word)：\(compactDefinition(seed.definitionZH))" : explanation,
                generatedByAI: true
            )

        case .contextCloze, .synonymNuance, .mixed:
            guard !sentence.isEmpty,
                  let rawOptions = obj["options"] as? [String] else { return nil }
            let masked = ensureBlank(in: sentence, word: seed.word)
            let concreteType: AIQuizQuestionType = (type == .synonymNuance) ? .synonymNuance : .contextCloze
            var cleaned = deduplicateNonEmpty(rawOptions, caseInsensitive: true)
            // 确保正确答案（目标词）一定在选项里
            if !cleaned.contains(where: { $0.caseInsensitiveCompare(seed.word) == .orderedSame }) {
                if cleaned.count >= 4 { cleaned.removeLast() }
                cleaned.insert(seed.word, at: 0)
            }
            for syn in seed.synonyms where cleaned.count < 4 {
                if !cleaned.contains(where: { $0.caseInsensitiveCompare(syn) == .orderedSame }) {
                    cleaned.append(syn)
                }
            }
            for d in distractorPool where cleaned.count < 4 {
                if !cleaned.contains(where: { $0.caseInsensitiveCompare(d.word) == .orderedSame }) {
                    cleaned.append(d.word)
                }
            }
            guard cleaned.count >= 2 else { return nil }
            let finalOpts = deterministicShuffle(Array(cleaned.prefix(4)), seed: shuffleSeed ^ seed.word.hashValue)
            guard let correctIdx = finalOpts.firstIndex(where: { $0.caseInsensitiveCompare(seed.word) == .orderedSame }) else {
                return nil
            }
            let promptText = concreteType == .synonymNuance
                ? "辨析近义词，选出最贴合该语境的单词："
                : "选择最恰当的单词填入横线处："
            return AIQuizQuestion(
                vocabID: seed.vocabID,
                word: seed.word,
                type: concreteType,
                prompt: promptText,
                sentence: masked,
                hint: nil,
                options: finalOpts,
                correctIndex: correctIdx,
                expectedAnswer: finalOpts[correctIdx],
                explanation: explanation.isEmpty ? "\(seed.word)：\(compactDefinition(seed.definitionZH))" : explanation,
                generatedByAI: true
            )
        }
    }

    /// 当 AI 返回格式异常时，基于本地词典真实数据构造保底题目（绝不出现空题或中断）。
    public static func fallbackQuestion(for seed: AIQuizSeedWord,
                                        type: AIQuizQuestionType,
                                        distractorPool: [AIQuizSeedWord],
                                        shuffleSeed: Int = 0) -> AIQuizQuestion {
        let shortDef = compactDefinition(seed.definitionZH)
        let concrete: AIQuizQuestionType = type == .mixed ? .meaningChoice : type

        if concrete == .spellingFill {
            let sentence = seed.exampleEN.map { ensureBlank(in: $0, word: seed.word) }
                ?? "Please fill in the word meaning \"\(shortDef)\": ____."
            let first = seed.word.prefix(1)
            return AIQuizQuestion(
                vocabID: seed.vocabID,
                word: seed.word,
                type: .spellingFill,
                prompt: "根据中文释义与例句，拼写出横线处单词：",
                sentence: sentence,
                hint: "\(shortDef) · 首字母：\(first)…（共 \(seed.word.count) 字母）",
                options: [],
                correctIndex: 0,
                expectedAnswer: seed.word,
                explanation: "\(seed.word)：\(shortDef)",
                generatedByAI: false
            )
        }

        if (concrete == .contextCloze || concrete == .synonymNuance), let ex = seed.exampleEN, !ex.trimmed.isEmpty {
            var opts = [seed.word]
            for syn in seed.synonyms where opts.count < 4 {
                if !opts.contains(where: { $0.caseInsensitiveCompare(syn) == .orderedSame }) { opts.append(syn) }
            }
            for d in distractorPool where opts.count < 4 {
                if !opts.contains(where: { $0.caseInsensitiveCompare(d.word) == .orderedSame }) { opts.append(d.word) }
            }
            let backupWords = ["maintain", "approach", "concept", "evident"]
            for w in backupWords where opts.count < 4 {
                if !opts.contains(where: { $0.caseInsensitiveCompare(w) == .orderedSame }) { opts.append(w) }
            }
            let shuffled = deterministicShuffle(opts, seed: shuffleSeed ^ seed.word.hashValue)
            let idx = shuffled.firstIndex(where: { $0.caseInsensitiveCompare(seed.word) == .orderedSame }) ?? 0
            return AIQuizQuestion(
                vocabID: seed.vocabID,
                word: seed.word,
                type: concrete,
                prompt: "选择最恰当的单词填入例句横线处：",
                sentence: ensureBlank(in: ex, word: seed.word),
                hint: nil,
                options: shuffled,
                correctIndex: idx,
                expectedAnswer: shuffled[idx],
                explanation: "\(seed.word)：\(shortDef)",
                generatedByAI: false
            )
        }

        // 默认词义单选保底
        var defs = [shortDef]
        for d in distractorPool where defs.count < 4 {
            let candidate = compactDefinition(d.definitionZH)
            if !candidate.isEmpty && !defs.contains(candidate) { defs.append(candidate) }
        }
        let backupDefs = ["v. 维持；保持", "adj. 明显的；清楚的", "n. 概念；观念", "v. 接近；处理"]
        for b in backupDefs where defs.count < 4 {
            if !defs.contains(b) { defs.append(b) }
        }
        let shuffled = deterministicShuffle(defs, seed: shuffleSeed ^ seed.word.hashValue)
        let idx = shuffled.firstIndex(of: shortDef) ?? 0
        return AIQuizQuestion(
            vocabID: seed.vocabID,
            word: seed.word,
            type: .meaningChoice,
            prompt: "选择单词「\(seed.word)」对应的中文释义：",
            sentence: seed.exampleEN,
            hint: seed.phonetic.map { "/\($0)/" },
            options: shuffled,
            correctIndex: idx,
            expectedAnswer: shortDef,
            explanation: "\(seed.word)：\(shortDef)",
            generatedByAI: false
        )
    }

    // MARK: - Helpers

    public static func extractJSONObject(from raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            if let firstNewline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: firstNewline)...])
            }
            if let closeFence = text.range(of: "```", options: .backwards) {
                text = String(text[..<closeFence.lowerBound])
            }
        }
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}") ,
              start <= end else {
            return nil
        }
        return String(text[start...end])
    }

    private static func compactDefinition(_ raw: String) -> String {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let joined = lines.prefix(2).joined(separator: "；")
        if joined.count > 44 {
            return String(joined.prefix(44)) + "…"
        }
        return joined.isEmpty ? "暂无本地释义" : joined
    }

    private static func ensureBlank(in sentence: String, word: String) -> String {
        if sentence.contains("____") || sentence.contains("___") {
            return sentence
        }
        let escaped = NSRegularExpression.escapedPattern(for: word)
        if let regex = try? NSRegularExpression(pattern: "\\b\(escaped)\\w*\\b", options: [.caseInsensitive]) {
            let ns = sentence as NSString
            let range = NSRange(location: 0, length: ns.length)
            let replaced = regex.stringByReplacingMatches(in: sentence, options: [], range: range, withTemplate: "____")
            if replaced != sentence { return replaced }
        }
        return sentence + " (____)"
    }

    private static func deduplicateNonEmpty(_ items: [String], caseInsensitive: Bool = false) -> [String] {
        var out: [String] = []
        for raw in items {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            let dup = caseInsensitive
                ? out.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame })
                : out.contains(t)
            if !dup { out.append(t) }
        }
        return out
    }

    private static func parseBool(_ value: Any?) -> Bool? {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        if let s = (value as? String)?.lowercased().trimmed {
            if s == "true" || s == "yes" || s == "正确" { return true }
            if s == "false" || s == "no" || s == "错误" { return false }
        }
        return nil
    }

    private static func deterministicShuffle<T>(_ array: [T], seed: Int) -> [T] {
        guard array.count > 1 else { return array }
        var copy = array
        var state = UInt64(bitPattern: Int64(seed == 0 ? 0x9E37_79B9 : seed))
        for i in stride(from: copy.count - 1, through: 1, by: -1) {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let j = Int(state % UInt64(i + 1))
            if i != j { copy.swapAt(i, j) }
        }
        return copy
    }
}
