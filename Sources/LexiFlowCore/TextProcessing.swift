import Foundation

// MARK: - PDF / 文本清洗

public struct CleanedText: Sendable, Equatable {
    public let original: String
    public let text: String
    public let mergedLineBreaks: Int
    public let hyphenRepairs: Int
    public let whitespaceNormalized: Bool

    public var wasCleaned: Bool { mergedLineBreaks > 0 || hyphenRepairs > 0 || whitespaceNormalized }

    public var summary: String {
        var parts: [String] = []
        if hyphenRepairs > 0 { parts.append("修复了 \(hyphenRepairs) 处断词") }
        if mergedLineBreaks > 0 { parts.append("合并了 \(mergedLineBreaks) 处断行") }
        if parts.isEmpty && whitespaceNormalized { parts.append("已整理空白") }
        return parts.joined(separator: "，")
    }
}

public enum TextCleaner {
    public enum Hint: Sendable { case auto, pdf, web, plain }

    private static let sentenceEndings: Set<Character> = [".", "!", "?", "。", "！", "？", ":", "：", ";", "；"]
    private static let cjkRange: ClosedRange<UInt32> = 0x4E00...0x9FFF

    public static func clean(_ raw: String, hint: Hint = .auto) -> CleanedText {
        let normalizedNewlines = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var text = normalizedNewlines.precomposedStringWithCanonicalMapping
        // 去掉零宽字符
        let zeroWidth: [Character] = ["\u{200B}", "\u{200C}", "\u{200D}", "\u{FEFF}"]
        text.removeAll(where: { zeroWidth.contains($0) })

        let rawLines = text.components(separatedBy: "\n")
        var output: [String] = []
        var merged = 0
        var hyphens = 0
        var whitespaceNormalized = false
        var inCodeFence = false

        for rawLine in rawLines {
            let isFence = rawLine.trimmingCharacters(in: .whitespaces).hasPrefix("```")
            if isFence { inCodeFence.toggle() }

            let line = normalizedLine(rawLine, normalizeWhitespace: !inCodeFence)
            if line != rawLine && !inCodeFence { whitespaceNormalized = true }

            if line.isEmpty {
                if output.last != "" { output.append("") }
                continue
            }
            guard let previous = output.last, !previous.isEmpty, !inCodeFence else {
                output.append(line)
                continue
            }

            let previousIsCode = looksLikeCode(previous)
            let lineIsCode = looksLikeCode(line)
            if previousIsCode || lineIsCode {
                output.append(line)
                continue
            }

            if shouldMerge(previous: previous, next: line) {
                if previous.hasSuffix("-"), previous.count > 1,
                   let beforeDash = previous.dropLast().last, beforeDash.isLetter,
                   let first = line.first, first.isLowercase {
                    output[output.count - 1] = String(previous.dropLast()) + line
                    hyphens += 1
                } else {
                    let joinSpace = !(previous.last.map(isCJK) ?? false && line.first.map(isCJK) ?? false)
                    output[output.count - 1] = previous + (joinSpace ? " " : "") + line
                    merged += 1
                }
            } else {
                output.append(line)
            }
        }

        // 折叠超过 2 个的连续空行
        var collapsed: [String] = []
        var blankRun = 0
        for line in output {
            if line.isEmpty {
                blankRun += 1
                if blankRun <= 2 { collapsed.append(line) }
            } else {
                blankRun = 0
                collapsed.append(line)
            }
        }
        while collapsed.last == "" { collapsed.removeLast() }
        while collapsed.first == "" { collapsed.removeFirst() }

        return CleanedText(original: raw,
                           text: collapsed.joined(separator: "\n"),
                           mergedLineBreaks: merged,
                           hyphenRepairs: hyphens,
                           whitespaceNormalized: whitespaceNormalized)
    }

    private static func normalizedLine(_ line: String, normalizeWhitespace: Bool) -> String {
        // 代码缩进/URL 行保留原始缩进，供 looksLikeCode 判断与代码展示
        if line.hasPrefix("    ") || line.hasPrefix("\t") || line.contains("://") {
            var code = line
            while code.hasSuffix(" ") || code.hasSuffix("\t") { code.removeLast() }
            return code
        }
        var l = line
        if normalizeWhitespace {
            // 折叠行内 2 个以上连续空格为 1 个；保留制表符作为单空格
            l = l.replacingOccurrences(of: "\t", with: " ")
            l = l.replacingOccurrences(of: #"[ ]{2,}"#, with: " ", options: .regularExpression)
        }
        return l.trimmingCharacters(in: .whitespaces)
    }

    private static func shouldMerge(previous: String, next: String) -> Bool {
        guard let last = previous.last, let first = next.first else { return false }
        if sentenceEndings.contains(last) { return false }
        if previous.count < 2 { return false }
        if previous.hasPrefix("#") || previous.hasPrefix(">") || previous.hasPrefix("- ") || previous.hasPrefix("• ") { return false }
        if previous.trimmingCharacters(in: .whitespaces).range(of: #"^\d+[\.)]\s"#, options: .regularExpression) != nil { return false }
        if next.trimmingCharacters(in: .whitespaces).range(of: #"^(\d+[\.)]|[-*•])\s"#, options: .regularExpression) != nil { return false }
        // 下一行像标题：全大写较短，不合并
        if next.count < 40 && next == next.uppercased() && next.rangeOfCharacter(from: .letters) != nil { return false }
        if previous.count < 40 && previous == previous.uppercased() && previous.rangeOfCharacter(from: .letters) != nil { return false }
        // 以断词连字符结尾
        if previous.hasSuffix("-"), previous.count > 1 {
            let before = previous.dropLast().last
            if before?.isLetter == true, first.isLowercase { return true }
        }
        if first.isLowercase || first.isNumber { return true }
        if isCJK(first) || first == "(" || first == "（" || first == "\"" || first == "“" || first == "," || first == "，" { return true }
        return false
    }

    private static func looksLikeCode(_ line: String) -> Bool {
        if line.hasPrefix("    ") || line.hasPrefix("\t") { return true }
        if line.contains("://") { return true }
        if line.hasPrefix("```") { return true }
        return false
    }

    private static func isCJK(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first else { return false }
        return cjkRange.contains(scalar.value)
    }
}

// MARK: - 词典释义结构化

public struct DefinitionGroup: Sendable, Equatable, Identifiable {
    public var id: String { (pos ?? "sense") + "|" + senses.joined(separator: "|") }
    public var pos: String?
    public var senses: [String]

    public init(pos: String?, senses: [String]) {
        self.pos = pos
        self.senses = senses
    }
}

public enum DictionaryDefinitionFormatter {
    private static let posPattern = #"^((?:(?:n|v|vt|vi|adj|adv|prep|conj|pron|num|int|interj|art|aux|abbr|pl|det|modal)\.?(?:\s*[&/,]\s*|[./])?)+)\s*"#

    /// 解析 ECDICT translation 文本：按换行 → 词性 → 分号义项 分组。
    public static func parseChinese(_ raw: String?) -> [DefinitionGroup] {
        guard let raw, !raw.trimmed.isEmpty else { return [] }
        var groups: [DefinitionGroup] = []
        var groupIndexByPos: [String: Int] = [:]

        for rawLine in raw.components(separatedBy: .newlines) {
            var line = rawLine.trimmed
            guard !line.isEmpty else { continue }
            if line.hasPrefix("- ") || line.hasPrefix("• ") { line.removeFirst(2) }

            var pos: String?
            if let regex = try? NSRegularExpression(pattern: posPattern, options: [.caseInsensitive]) {
                let ns = line as NSString
                if let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                   match.range.length > 0 {
                    let found = ns.substring(with: match.range(at: 1)).trimmed
                    let known = ["n", "v", "vt", "vi", "adj", "adv", "prep", "conj", "pron", "num",
                                 "int", "interj", "art", "aux", "abbr", "pl", "det", "modal"]
                    let normalized = found.lowercased().replacingOccurrences(of: " ", with: "")
                    if !normalized.isEmpty && known.contains(where: { normalized.contains($0) }) {
                        pos = formatPOS(found)
                        line = ns.substring(from: match.range.location + match.range.length).trimmed
                    }
                }
            }
            guard !line.isEmpty else { continue }
            let senses = line
                .components(separatedBy: CharacterSet(charactersIn: "；;"))
                .map { $0.trimmed }
                .filter { !$0.isEmpty }
            guard !senses.isEmpty else { continue }
            let key = pos ?? "_"
            if let idx = groupIndexByPos[key] {
                groups[idx].senses.append(contentsOf: senses)
            } else {
                groupIndexByPos[key] = groups.count
                groups.append(DefinitionGroup(pos: pos, senses: senses))
            }
        }
        return groups
    }

    public static func formatPOS(_ raw: String) -> String {
        let cleaned = raw.lowercased().replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,/&"))
        // 处理 vt.&vi. 之类组合
        if cleaned.contains("&") {
            return cleaned.split(separator: "&").map { formatPOS(String($0)) }.joined(separator: "/")
        }
        if cleaned.contains("/") {
            return cleaned.split(separator: "/").map { formatPOS(String($0)) }.joined(separator: "/")
        }
        switch cleaned {
        case "n": return "n."
        case "v": return "v."
        case "vt": return "vt."
        case "vi": return "vi."
        case "adj": return "adj."
        case "adv": return "adv."
        case "prep": return "prep."
        case "conj": return "conj."
        case "pron": return "pron."
        case "num": return "num."
        case "int", "interj": return "int."
        case "art": return "art."
        case "aux": return "aux."
        case "abbr": return "abbr."
        case "pl": return "pl."
        case "det": return "det."
        case "modal": return "modal"
        default: return cleaned.isEmpty ? cleaned : cleaned + "."
        }
    }

    /// 解析 WordNet 英文释义（多行以分号/换行分隔）。
    public static func parseEnglish(_ raw: String?) -> [DefinitionGroup] {
        guard let raw, !raw.trimmed.isEmpty else { return [] }
        var senses: [String] = []
        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmed
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("• ") {
                senses.append(String(trimmed.dropFirst(2)).trimmed)
            } else {
                senses.append(trimmed)
            }
        }
        return senses.isEmpty ? [] : [DefinitionGroup(pos: nil, senses: senses)]
    }

    /// 解析 `DCSCopyTextDefinition` 返回的单行粘连文本为结构化分组，绝不裸显。
    public static func parseSystemDefinition(_ raw: String?) -> [DefinitionGroup] {
        guard let raw, !raw.trimmed.isEmpty else { return [] }
        var text = raw.trimmed
            .replacingOccurrences(of: "\r\n", with: "\n")
        // 主词条、音标与释义用 "|" / "•" / 换行分隔
        let segments = text
            .replacingOccurrences(of: "•", with: "\n")
            .replacingOccurrences(of: "|", with: "\n")
            .components(separatedBy: .newlines)
            .map { $0.trimmed }
            .filter { !$0.isEmpty }
        guard !segments.isEmpty else { return [] }

        var groups: [DefinitionGroup] = []
        let ipaSymbols = CharacterSet(charactersIn: "ˈˌəʃʒθðŋæɑɔɜɪʊʌɡː")
        for (idx, segment) in segments.enumerated() {
            // 首个单词段通常是词头；单独的音标段跳过
            if idx == 0, segment.split(separator: " ").count == 1 || segment.lowercased() == text.lowercased() {
                continue
            }
            if segment.rangeOfCharacter(from: ipaSymbols) != nil, !segment.contains(" ") {
                continue
            }
            if segment.unicodeScalars.allSatisfy({ $0.value >= 0x0250 && $0.value <= 0x02FF || $0.value >= 0x02B0 && $0.value <= 0x036F }) {
                continue
            }
            var pos: String?
            var content = segment
            let englishPOS: [(String, String)] = [
                ("noun", "n."), ("verb", "v."), ("adjective", "adj."), ("adverb", "adv."),
                ("preposition", "prep."), ("conjunction", "conj."), ("pronoun", "pron."),
                ("interjection", "int."), ("determiner", "det."), ("prefix", "pref."), ("suffix", "suff.")
            ]
            let lowered = content.lowercased()
            for (word, tag) in englishPOS {
                if lowered.hasPrefix(word + " ") || lowered.hasPrefix(word + "(") {
                    pos = tag
                    content = String(content.dropFirst(word.count)).trimmingCharacters(in: .whitespaces)
                    break
                }
            }
            if content.hasPrefix(":" ) { content.removeFirst() }
            content = content.trimmingCharacters(in: .whitespaces)
            guard !content.isEmpty else { continue }
            // 释义内的多个义项：分号、或 " 2. " 编号拆分
            var pieces = content
                .replacingOccurrences(of: #"\s+(?=\d+\.\s)"#, with: "\n", options: .regularExpression)
                .components(separatedBy: .newlines)
                .flatMap { $0.components(separatedBy: "; ") }
                .map { $0.trimmed }
                .filter { !$0.isEmpty }
            // 过长的单行原文按 ", " 不做拆分，保持可读
            for i in pieces.indices {
                pieces[i] = pieces[i].replacingOccurrences(of: #"^\d+\.\s*"#, with: "", options: .regularExpression)
            }
            if pieces.isEmpty { pieces = [content] }
            if let pos, let idx = groups.firstIndex(where: { $0.pos == pos }) {
                groups[idx].senses.append(contentsOf: pieces)
            } else {
                groups.append(DefinitionGroup(pos: pos, senses: pieces))
            }
        }
        return groups
    }

    /// 纯文本预览（列表行使用）：一行一个词性，分号分隔义项。
    public static func preview(_ groups: [DefinitionGroup], limit: Int = 80) -> String {
        guard !groups.isEmpty else { return "" }
        let line = groups.prefix(2).map { group -> String in
            let body = group.senses.prefix(2).joined(separator: "；")
            if let pos = group.pos { return "\(pos) \(body)" }
            return body
        }.joined(separator: "  ")
        return line.count > limit ? String(line.prefix(limit)) + "…" : line
    }
}

// MARK: - 填空

public struct ClozeResult: Sendable, Equatable {
    public let blankedSentence: String
    public let answer: String
    public let blankCount: Int
    public var didReplace: Bool { blankCount > 0 }
}

public enum ClozeBuilder {
    public static func build(sentence: String, word: String, lemma: String? = nil, extraForms: [String] = []) -> ClozeResult {
        let trimmed = sentence.trimmed
        guard !trimmed.isEmpty else { return ClozeResult(blankedSentence: sentence, answer: word, blankCount: 0) }
        var forms = Set<String>()
        forms.insert(word.lowercased())
        if let lemma, !lemma.isEmpty { forms.insert(lemma.lowercased()) }
        for f in extraForms where !f.isEmpty { forms.insert(f.lowercased()) }
        // 简单词形变化候选（用于填空匹配）
        for base in [word.lowercased(), (lemma ?? "").lowercased()] where !base.isEmpty {
            for suffix in ["s", "es", "ed", "d", "ing", "er", "est"] {
                forms.insert(base + suffix)
            }
            if base.hasSuffix("e") { forms.insert(String(base.dropLast()) + "ing") }
            if base.hasSuffix("y") { forms.insert(String(base.dropLast()) + "ies"); forms.insert(String(base.dropLast()) + "ied") }
        }
        let sorted = forms.filter { !$0.isEmpty }.sorted { $0.count > $1.count }
        let pattern = "(?i)\\b(" + sorted.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|") + ")\\b"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return ClozeResult(blankedSentence: sentence, answer: word, blankCount: 0)
        }
        let ns = trimmed as NSString
        let matches = regex.matches(in: trimmed, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else {
            return ClozeResult(blankedSentence: sentence, answer: word, blankCount: 0)
        }
        let mutable = NSMutableString(string: trimmed)
        for match in matches.reversed() {
            mutable.replaceCharacters(in: match.range, with: "____")
        }
        return ClozeResult(blankedSentence: mutable as String, answer: word, blankCount: matches.count)
    }
}
