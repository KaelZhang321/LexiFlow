import Foundation

public struct ExternalExampleSeed: Sendable, Equatable {
    public let word: String
    public let normalizedWord: String
    public let sentence: String
    public let translation: String?
    public let source: String

    public init(word: String, sentence: String, translation: String? = nil, source: String = "用户导入") {
        self.word = word.trimmed
        self.normalizedWord = word.normalizedWordKey
        self.sentence = sentence.trimmed
        let t = translation?.trimmed
        self.translation = (t?.isEmpty == false) ? t : nil
        self.source = source
    }
}

public enum ExternalImportError: LocalizedError {
    case unsupportedFile
    case empty
    case unzipFailed
    case missingAnkiDatabase

    public var errorDescription: String? {
        switch self {
        case .unsupportedFile: return "不支持的文件类型；请选择 .apkg、CSV 或 TSV 文件"
        case .empty: return "文件中没有可导入的例句"
        case .unzipFailed: return "无法解压 Anki 牌组"
        case .missingAnkiDatabase: return "Anki 牌组中未找到 collection.anki2"
        }
    }
}

public enum ExternalExampleParser {
    public static func parseFile(url: URL) throws -> (name: String, seeds: [ExternalExampleSeed]) {
        let ext = url.pathExtension.lowercased()
        let base = url.deletingPathExtension().lastPathComponent
        let seeds: [ExternalExampleSeed]
        if ext == "apkg" {
            seeds = try parseAPKG(url: url, sourceName: base)
        } else if ext == "csv" || ext == "tsv" || ext == "txt" {
            seeds = try parseCSVOrTSV(url: url, sourceName: base)
        } else {
            throw ExternalImportError.unsupportedFile
        }
        guard !seeds.isEmpty else { throw ExternalImportError.empty }
        return (base, seeds)
    }

    private static func cleanField(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "<br\\s*/?>", with: " ", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "&nbsp;", with: " ")
        s = s.replacingOccurrences(of: "&amp;", with: "&")
        s = s.replacingOccurrences(of: "&quot;", with: "\"")
        s = s.replacingOccurrences(of: "&#39;", with: "'")
        s = s.replacingOccurrences(of: "&lt;", with: "<")
        s = s.replacingOccurrences(of: "&gt;", with: ">")
        return s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmed
    }

    private static func containsCJK(_ s: String) -> Bool {
        s.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value) || (0xF900...0xFAFF).contains(scalar.value)
        }
    }

    private static func parseCSVOrTSV(url: URL, sourceName: String) throws -> [ExternalExampleSeed] {
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
            throw ExternalImportError.empty
        }
        let lines = text.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.trimmed.isEmpty }
        guard let first = lines.first else { return [] }
        let isTab = first.filter { $0 == "\t" }.count > first.filter { $0 == "," }.count
        let rows: [[String]]
        if isTab {
            rows = lines.map { line in line.components(separatedBy: "\t").map { $0.trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) } }
        } else {
            rows = CSVCodec.parse(text)
        }
        guard let header = rows.first else { return [] }
        let lowerHeader = header.map { $0.lowercased().trimmed }
        let hasHeader = lowerHeader.contains { cell in
            cell == "word" || cell == "单词" || cell == "term" || cell == "headword" || cell.contains("example") || cell.contains("例句")
        }
        func index(of aliases: [String]) -> Int? {
            guard hasHeader else { return nil }
            return lowerHeader.firstIndex { cell in aliases.contains { cell == $0 || cell.contains($0) } }
        }
        let wordIdx = index(of: ["word", "单词", "词", "term", "headword"]) ?? 0
        let exampleIdx = index(of: ["example sentence", "example_en", "example", "sentence", "例句"]) ?? (header.count >= 3 ? 2 : 1)
        let transIdx = index(of: ["example_translation", "translation", "例句翻译", "翻译"]) ?? index(of: ["meaning", "释义", "中文"]) ?? (header.count >= 4 ? 3 : nil)
        let startRow = hasHeader ? 1 : 0
        var seeds: [ExternalExampleSeed] = []
        var seen = Set<String>()
        for row in rows.dropFirst(startRow) {
            guard row.indices.contains(wordIdx), row.indices.contains(exampleIdx) else { continue }
            let word = cleanField(row[wordIdx])
            let sentence = cleanField(row[exampleIdx])
            guard !word.isEmpty, word.count <= 80, sentence.count >= 3, sentence.count <= 300 else { continue }
            let translation = transIdx.flatMap { row.indices.contains($0) ? cleanField(row[$0]) : "" }
            let key = word.normalizedWordKey + "|" + sentence.lowercased()
            guard seen.insert(key).inserted else { continue }
            seeds.append(ExternalExampleSeed(word: word, sentence: sentence, translation: translation, source: sourceName))
        }
        return seeds
    }

    private static func parseAPKG(url: URL, sourceName: String) throws -> [ExternalExampleSeed] {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("lexiflow-apkg-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-o", "-q", url.path, "-d", tmp.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw ExternalImportError.unzipFailed
        }
        guard process.terminationStatus == 0 else { throw ExternalImportError.unzipFailed }
        let candidates = ["collection.anki21", "collection.anki2"]
        guard let dbURL = candidates.map({ tmp.appendingPathComponent($0) }).first(where: { fm.fileExists(atPath: $0.path) }) else {
            throw ExternalImportError.missingAnkiDatabase
        }
        let conn = try SQLiteConnection(path: dbURL.path, readonly: true)
        let rows = try conn.query("SELECT flds FROM notes LIMIT 5000")
        var seeds: [ExternalExampleSeed] = []
        var seen = Set<String>()
        for row in rows {
            guard let flds = row.string("flds"), !flds.isEmpty else { continue }
            let fields = flds.components(separatedBy: "\u{1f}").map(cleanField)
            guard let first = fields.first, !first.isEmpty, first.count <= 80 else { continue }
            let word = first
            let rest = Array(fields.dropFirst())
            let sentence = rest.first(where: { field in
                field.count >= 8 && field.count <= 260 && field.lowercased().contains(word.lowercased())
                    && field.split(whereSeparator: \.isWhitespace).count >= 2 && !containsCJK(field)
            }) ?? rest.first(where: { field in
                field.count >= 12 && field.count <= 240 && field.split(whereSeparator: \.isWhitespace).count >= 2
                    && field.unicodeScalars.filter { CharacterSet.letters.contains($0) && $0.isASCII }.count > field.count / 2
            })
            guard let sentence else { continue }
            let translation = rest.first(where: { containsCJK($0) && $0 != sentence })
            let key = word.normalizedWordKey + "|" + sentence.lowercased()
            guard seen.insert(key).inserted else { continue }
            seeds.append(ExternalExampleSeed(word: word, sentence: sentence, translation: translation, source: sourceName))
        }
        return seeds
    }
}
