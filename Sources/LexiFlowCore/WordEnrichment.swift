import Foundation

// MARK: - 词根词缀

public struct RootAffix: Sendable, Equatable, Identifiable, Codable {
    public enum Kind: String, Sendable, Codable {
        case prefix, root, suffix, note

        public var label: String {
            switch self {
            case .prefix: return "前缀"
            case .root: return "词根"
            case .suffix: return "后缀"
            case .note: return "记忆提示"
            }
        }
    }

    public var id: String { "\(kind.rawValue):\(text)" }
    public var kind: Kind
    public var text: String
    public var meaning: String

    public init(kind: Kind, text: String, meaning: String) {
        self.kind = kind
        self.text = text
        self.meaning = meaning
    }
}

public enum WordRootAnalyzer {
    private static let prefixes: [(String, String)] = [
        ("counter-", "反对/相反"), ("inter-", "在…之间/相互"), ("trans-", "跨越/转变"), ("super-", "超过/超级"),
        ("under-", "不足/在…下"), ("micro-", "微小"), ("multi-", "多"), ("anti-", "反对"), ("auto-", "自己/自动"),
        ("over-", "过度/在上"), ("post-", "在…之后"), ("pre-", "在…之前"), ("pro-", "向前/支持"), ("sub-", "在下/次"),
        ("tele-", "远距离"), ("dis-", "不/分开"), ("mis-", "错误"), ("non-", "非"), ("out-", "向外/超过"),
        ("bio-", "生命"), ("geo-", "地球"), ("co-", "共同"), ("con-", "共同/一起"), ("com-", "共同/一起"),
        ("de-", "向下/去除"), ("en-", "使…"), ("em-", "使…"), ("ex-", "向外/前任"), ("e-", "出来/向外"),
        ("in-", "不/向内"), ("im-", "不/向内"), ("re-", "再次/回"), ("un-", "不/相反"), ("uni-", "单一"),
        ("mono-", "单一"), ("poly-", "多"), ("per-", "贯穿/完全"), ("pre-", "预先")
    ]

    private static let suffixes: [(String, String)] = [
        ("-ization", "名词：…化过程"), ("-ation", "名词：行为/结果"), ("-ition", "名词：行为/状态"),
        ("-tion", "名词：行为/状态"), ("-sion", "名词：行为/结果"), ("-ment", "名词：行为/结果"),
        ("-ness", "名词：性质/状态"), ("-ship", "名词：身份/状态"), ("-hood", "名词：时期/状态"),
        ("-ity", "名词：性质/状态"), ("-ance", "名词：性质/行为"), ("-ence", "名词：性质/状态"),
        ("-able", "形容词：可…的"), ("-ible", "形容词：可…的"), ("-ful", "形容词：充满…的"),
        ("-less", "形容词：无…的"), ("-ous", "形容词：有…性质的"), ("-ive", "形容词：有…倾向的"),
        ("-al", "形容词：…的"), ("-ic", "形容词：…的"), ("-ical", "形容词：…的"), ("-ary", "形容词/名词：…的/场所"),
        ("-ant", "形容词/名词：…的/人"), ("-ent", "形容词/名词：…的/人"), ("-ly", "副词：…地；形容词：…的"),
        ("-ize", "动词：使…"), ("-ise", "动词：使…"), ("-ify", "动词：使…"), ("-ate", "动词：使…/做"),
        ("-ist", "名词：人/从事者"), ("-ism", "名词：主义/学说"), ("-er", "名词：人/物"), ("-or", "名词：人/物"),
        ("-ing", "动名词/现在分词"), ("-ed", "过去式/过去分词"), ("-ward", "副词：向…方向"),
        ("-es", "复数/第三人称单数"), ("-s", "复数/第三人称单数")
    ]

    private static let roots: [(String, String)] = [
        ("spect", "看"), ("struct", "建造"), ("script", "写"), ("scrib", "写"), ("cred", "相信"),
        ("duct", "引导"), ("duc", "引导"), ("miss", "送/派"), ("mit", "送/派"), ("tract", "拉/拖"),
        ("ject", "投/扔"), ("vis", "看"), ("vid", "看"), ("aud", "听"), ("graph", "写/画"),
        ("phon", "声音"), ("log", "言语/学科"), ("bio", "生命"), ("geo", "地球"), ("hydro", "水"),
        ("therm", "热"), ("chron", "时间"), ("cycl", "圆/环"), ("fect", "做"), ("fact", "做"),
        ("form", "形状"), ("gener", "产生"), ("gress", "行走"), ("grad", "步/级"), ("lect", "选择/读"),
        ("leg", "读/选择"), ("mot", "移动"), ("mov", "移动"), ("nat", "出生"), ("nov", "新"),
        ("path", "感觉/疾病"), ("ped", "脚"), ("puls", "推/驱动"), ("pel", "推/驱动"), ("pend", "悬挂/称量"),
        ("rupt", "断裂"), ("sect", "切/割"), ("sens", "感觉"), ("sequ", "跟随"), ("sol", "太阳/单独"),
        ("tempor", "时间"), ("terr", "土地"), ("vers", "转"), ("vert", "转"), ("voc", "声音/叫喊"),
        ("viv", "生命"), ("vit", "生命"), ("ann", "年"), ("aqua", "水"), ("bibl", "书"),
        ("cent", "百"), ("circ", "圆"), ("corp", "身体"), ("dent", "牙齿"), ("equ", "相等"),
        ("fin", "结束/界限"), ("flu", "流动"), ("fract", "打破"), ("grat", "感谢/令人愉快"), ("lingu", "语言"),
        ("loc", "地方"), ("magn", "大"), ("mal", "坏"), ("mar", "海"), ("medi", "中间"),
        ("memor", "记忆"), ("meter", "测量"), ("migr", "迁移"), ("norm", "标准"), ("oper", "工作"),
        ("ordin", "顺序"), ("part", "部分"), ("pass", "通过"), ("phil", "爱"), ("photo", "光"),
        ("prim", "第一"), ("psych", "心理"), ("reg", "规则/统治"), ("simil", "相似"), ("soci", "社会"),
        ("spir", "呼吸/精神"), ("stat", "站立/状态"), ("tang", "触摸"), ("techn", "技术"), ("tend", "伸展"),
        ("termin", "边界/结束"), ("urb", "城市"), ("vac", "空"), ("val", "价值"), ("ven", "来"),
        ("ver", "真实"), ("via", "道路"), ("dict", "说"), ("port", "拿/运送"), ("pos", "放置"),
        ("merge", "沉没/浸入/合并"), ("merg", "沉没/浸入"), ("mers", "沉没/浸入"),
        ("gen", "产生/天赋/种类"), ("cept", "拿/抓"), ("fer", "带来/承载"), ("press", "压"),
        ("serve", "保持/服务"), ("tain", "握住/保持"), ("solve", "解开/溶解"), ("volve", "滚/转"),
        ("clude", "关闭"), ("clus", "关闭"), ("sume", "拿取"), ("sist", "站立"), ("cede", "走/让步")
    ]

    private static let rootCognates: [String: String] = [
        "merge": "同根词：merge（合并）、emerge（浮现）、submerge（淹没）、immerse（沉浸）、emergency（紧急情况）",
        "merg": "同根词：merge（合并）、emerge（浮现）、submerge（淹没）、immerse（沉浸）、emergency（紧急情况）",
        "mers": "同根词：immerse（沉浸）、submerge（淹没）、emerge（浮现）、merge（合并）",
        "gen": "同根词：genius（天才）、generate（产生）、genuine（真诚的）、general（普遍的）",
        "spect": "同根词：inspect（检查）、respect（尊重）、prospect（前景）、aspect（方面）",
        "struct": "同根词：structure（结构）、construct（建造）、instruct（指导）、destruct（破坏）",
        "duct": "同根词：conduct（传导/行为）、produce（生产）、introduce（介绍）、reduce（减少）",
        "tract": "同根词：attract（吸引）、extract（提取）、contract（合同/收缩）、distract（分心）",
        "ject": "同根词：project（项目/投射）、reject（拒绝）、inject（注入）、object（物体/反对）",
        "port": "同根词：import（进口）、export（出口）、transport（运输）、support（支持）"
    ]

    public static func analyze(word: String) -> [RootAffix] {
        let lower = word.normalizedWordKey
        guard lower.count >= 3, lower.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "'" }) else { return [] }
        var result: [RootAffix] = []
        var seen = Set<String>()

        for (prefix, meaning) in prefixes.sorted(by: { $0.0.count > $1.0.count }) {
            let raw = String(prefix.dropLast())
            // 如果去掉首字母就是已知词根（如 emerge = e- + merge），优先匹配单字母前缀，避免被 em- 误切
            if raw.count > 1, lower.hasPrefix("e"), roots.contains(where: { String(lower.dropFirst()).hasPrefix($0.0) }) {
                continue
            }
            if raw.count == 1 {
                let rest = String(lower.dropFirst())
                let matchesKnownRoot = roots.contains { rest.hasPrefix($0.0) }
                guard lower.hasPrefix(raw), matchesKnownRoot else { continue }
            } else {
                guard lower.hasPrefix(raw), lower.count > raw.count + 2 else { continue }
            }
            if seen.insert("p:" + raw).inserted {
                result.append(RootAffix(kind: .prefix, text: prefix, meaning: meaning))
            }
            break
        }

        for (root, meaning) in roots.sorted(by: { $0.0.count > $1.0.count }) {
            guard lower.contains(root), lower.count >= root.count else { continue }
            if seen.insert("r:" + root).inserted {
                result.append(RootAffix(kind: .root, text: root, meaning: meaning))
                if let cognates = rootCognates[root], seen.insert("c:" + root).inserted {
                    result.append(RootAffix(kind: .note, text: "同根扩展", meaning: cognates))
                }
            }
            if result.filter({ $0.kind == .root }).count >= 2 { break }
        }

        for (suffix, meaning) in suffixes.sorted(by: { $0.0.count > $1.0.count }) {
            let raw = String(suffix.dropFirst())
            guard lower.hasSuffix(raw), lower.count > raw.count + 2 else { continue }
            if seen.insert("s:" + raw).inserted {
                result.append(RootAffix(kind: .suffix, text: suffix, meaning: meaning))
            }
            if result.filter({ $0.kind == .suffix }).count >= 2 { break }
        }

        if result.isEmpty {
            result.append(RootAffix(kind: .note, text: word, meaning: "基础词或外来词，可整体记忆，并结合发音与例句巩固。"))
        }
        return result
    }
}

// MARK: - 语法 / 用法

public struct GrammarNote: Sendable, Equatable, Identifiable {
    public var id: String { title }
    public var title: String
    public var detail: String

    public init(title: String, detail: String) {
        self.title = title
        self.detail = detail
    }
}

public enum GrammarAdvisor {
    private static let tagLabels: [String: String] = [
        "zk": "中考", "gk": "高考", "cet4": "四级", "cet6": "六级", "ky": "考研",
        "toefl": "托福", "ielts": "雅思", "gre": "GRE"
    ]

    public static func notes(for entry: WordEntry) -> [GrammarNote] {
        var notes: [GrammarNote] = []
        var forms: [String: [String]] = [:]
        if let raw = entry.exchangeRaw {
            for part in raw.split(separator: "/") {
                let pieces = part.split(separator: ":", maxSplits: 1).map(String.init)
                guard pieces.count == 2 else { continue }
                forms[pieces[0], default: []].append(pieces[1])
            }
        }

        var verbLines: [String] = []
        if let v = forms["p"] { verbLines.append("过去式 " + v.joined(separator: " / ")) }
        if let v = forms["d"] { verbLines.append("过去分词 " + v.joined(separator: " / ")) }
        if let v = forms["i"] { verbLines.append("现在分词 " + v.joined(separator: " / ")) }
        if let v = forms["3"] { verbLines.append("第三人称单数 " + v.joined(separator: " / ")) }
        if !verbLines.isEmpty {
            notes.append(GrammarNote(title: "动词变化", detail: verbLines.joined(separator: "；")))
        }
        if let v = forms["s"], !v.isEmpty {
            notes.append(GrammarNote(title: "名词复数", detail: v.joined(separator: " / ")))
        }
        var degree: [String] = []
        if let v = forms["r"] { degree.append("比较级 " + v.joined(separator: " / ")) }
        if let v = forms["t"] { degree.append("最高级 " + v.joined(separator: " / ")) }
        if !degree.isEmpty {
            notes.append(GrammarNote(title: "比较等级", detail: degree.joined(separator: "；")))
        }

        let zh = entry.definitionZH ?? ""
        let posTokens = ["n.", "v.", "vt.", "vi.", "a.", "adj.", "ad.", "adv.", "prep.", "conj.", "pron.", "num.", "art."]
        let found = posTokens.filter { zh.contains($0 + " ") || zh.contains($0 + "\n") || zh.hasPrefix($0) }
        if !found.isEmpty {
            notes.append(GrammarNote(title: "词性分布", detail: found.map(posLabel).joined(separator: "、")))
        }

        if let first = found.first {
            let hint: String
            switch posLabel(first) {
            case "名词": hint = "名词：注意可数与不可数、单复数变化及常见搭配（如 a/an、of 短语）。"
            case "动词": hint = "动词：注意时态、语态变化及是否接宾语（及物/不及物）。"
            case "形容词": hint = "形容词：可作定语修饰名词或作表语，注意比较级与最高级。"
            case "副词": hint = "副词：常修饰动词、形容词或整个句子，注意在句中的位置。"
            default: hint = "结合例句观察该词在句中的位置与搭配。"
            }
            notes.append(GrammarNote(title: "用法提示", detail: hint))
        }

        let labels = entry.examTags.compactMap { tagLabels[$0] ?? $0 }
        if !labels.isEmpty {
            notes.append(GrammarNote(title: "考试范围", detail: labels.joined(separator: " · ")))
        }
        var extra: [String] = []
        if let collins = entry.collinsLevel { extra.append("柯林斯 \(collins) 星") }
        if entry.oxford3000 { extra.append("牛津 3000 核心词") }
        if let rank = entry.bncRank { extra.append("BNC 词频第 \(rank) 位") }
        if let rank = entry.frqRank { extra.append("COCA 词频第 \(rank) 位") }
        if !extra.isEmpty {
            notes.append(GrammarNote(title: "词频与分级", detail: extra.joined(separator: "；")))
        }
        return notes
    }

    private static func posLabel(_ token: String) -> String {
        switch token {
        case "n.": return "名词"
        case "v.", "vt.", "vi.": return "动词"
        case "a.", "adj.": return "形容词"
        case "ad.", "adv.": return "副词"
        case "prep.": return "介词"
        case "conj.": return "连词"
        case "pron.": return "代词"
        default: return token
        }
    }
}

// MARK: - 单词微课（离线短视频脚本）

public struct LessonSlide: Sendable, Equatable, Identifiable {
    public var id: Int
    public var kicker: String
    public var title: String
    public var lines: [String]
    public var symbol: String
    public var duration: Double

    public init(id: Int, kicker: String, title: String, lines: [String], symbol: String, duration: Double = 4.5) {
        self.id = id
        self.kicker = kicker
        self.title = title
        self.lines = lines
        self.symbol = symbol
        self.duration = duration
    }
}

public enum WordLessonBuilder {
    public static func build(for entry: WordEntry, groups: [DefinitionGroup]) -> [LessonSlide] {
        var slides: [LessonSlide] = []
        let phonetic = entry.phoneticUS ?? entry.phoneticUK ?? ""
        slides.append(LessonSlide(
            id: 0, kicker: "第 1 幕 · 读音", title: entry.word,
            lines: [phonetic.isEmpty ? "" : "/\(phonetic)/", "听美式与英式发音，跟读 3 次"],
            symbol: "waveform", duration: 4.0
        ))
        let defs = groups.flatMap { $0.senses }.prefix(3).map { $0 }
        slides.append(LessonSlide(
            id: 1, kicker: "第 2 幕 · 释义", title: entry.word,
            lines: defs.isEmpty ? ["暂无释义"] : defs, symbol: "text.book.closed", duration: 5.0
        ))
        let roots = WordRootAnalyzer.analyze(word: entry.word)
        slides.append(LessonSlide(
            id: 2, kicker: "第 3 幕 · 词根词缀", title: entry.word,
            lines: roots.map { "\($0.kind.label) \($0.text)：\($0.meaning)" }, symbol: "puzzlepiece.extension", duration: 5.5
        ))
        if let example = entry.examples.first {
            slides.append(LessonSlide(
                id: 3, kicker: "第 4 幕 · 例句", title: "在语境中记忆",
                lines: [example.en, example.zh], symbol: "quote.bubble", duration: 5.0
            ))
        } else {
            let grammar = GrammarAdvisor.notes(for: entry).first?.detail ?? "结合例句与搭配记忆"
            slides.append(LessonSlide(
                id: 4, kicker: "第 4 幕 · 用法", title: "语法与用法",
                lines: [grammar], symbol: "text.alignleft", duration: 5.0
            ))
        }
        let quizSentence = entry.examples.first?.en ?? "This is a good chance to use \"\(entry.word)\"."
        slides.append(LessonSlide(
            id: 5, kicker: "第 5 幕 · 随堂小测", title: "填空自测",
            lines: [ClozeBuilder.build(sentence: quizSentence, word: entry.word).blankedSentence, "答案：\(entry.word)"],
            symbol: "checkmark.circle", duration: 5.0
        ))
        return slides
    }
}
