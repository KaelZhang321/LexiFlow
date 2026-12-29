import Foundation
import CoreServices

/// 只读本地词典查询（内置词库 + 可选扩展）。所有 SQLite / 系统词典调用都在 actor 内串行执行，不占用主线程。
public actor DictionaryStore {
    private let connection: SQLiteConnection
    private var sourceMap: [Int: DictionarySourceInfo] = [:]
    private var allSources: [DictionarySourceInfo] = []
    private let hasExamplesTable: Bool
    private let hasCollocationsTable: Bool
    // 只读词典在进程内不会变化，用 NSCache 缓存热点词条与完整查询结果，避免重复 SQL + 系统词典 IPC。
    private let entryCache = NSCache<NSString, EntryBox>()
    private let outcomeCache = NSCache<NSString, OutcomeBox>()

    public init(path: String) throws {
        let conn = try SQLiteConnection(path: path, readonly: true)
        self.connection = conn
        entryCache.countLimit = 500
        outcomeCache.countLimit = 300
        self.hasExamplesTable = ((try? conn.scalarInt("SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='example_sentences'")) ?? 0) > 0
        self.hasCollocationsTable = ((try? conn.scalarInt("SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='collocations'")) ?? 0) > 0
        let (map, list) = try Self.loadSources(from: conn)
        self.sourceMap = map
        self.allSources = list
    }

    private nonisolated static func loadSources(from connection: SQLiteConnection) throws -> ([Int: DictionarySourceInfo], [DictionarySourceInfo]) {
        let rows = try connection.query("SELECT id, pack_id, name, version, license, attribution FROM dictionary_sources ORDER BY id")
        var map: [Int: DictionarySourceInfo] = [:]
        var list: [DictionarySourceInfo] = []
        for row in rows {
            let info = DictionarySourceInfo(
                packID: row.string("pack_id") ?? "unknown",
                name: row.string("name") ?? "未知词典",
                license: row.string("license") ?? "",
                attribution: row.string("attribution") ?? "",
                version: row.string("version")
            )
            if let id = row.int("id") { map[id] = info }
            list.append(info)
        }
        return (map, list)
    }

    public func sources() -> [DictionarySourceInfo] { allSources }

    public func source(forPackID packID: String) -> DictionarySourceInfo? {
        allSources.first { $0.packID == packID }
    }

    // MARK: Query waterfall

    public func lookup(_ rawQuery: String) async -> LookupOutcome {
        let started = Date()
        let query = rawQuery.trimmed
        if query.count <= 120, let cached = outcomeCache.object(forKey: query.lowercased() as NSString) {
            let hit = cached.outcome
            return LookupOutcome(
                resolution: hit.resolution,
                entry: hit.entry,
                systemDefinition: hit.systemDefinition,
                queryMilliseconds: max(0, Int(Date().timeIntervalSince(started) * 1000))
            )
        }
        let normalized = query.normalizedWordKey
        guard !normalized.isEmpty else {
            return LookupOutcome(resolution: LemmaResolution(originalQuery: query, lemma: nil, matchedBy: .none), entry: nil)
        }

        var resolution = LemmaResolution(originalQuery: query, lemma: nil, matchedBy: .none)
        var entry: WordEntry?

        // 1. 精确（归一化）命中
        if let exact = try? fetchEntry(normalizedWord: normalized) {
            entry = exact
            resolution = LemmaResolution(originalQuery: query, lemma: exact.word, matchedBy: normalized == query ? .exact : .caseInsensitive, candidates: [exact.word])
        } else if let candidates = try? fetchLemmas(forInflected: normalized), !candidates.isEmpty {
            // 2. 词形归并
            var resolvedEntry: WordEntry?
            for lemma in candidates {
                if let e = try? fetchEntry(normalizedWord: lemma.normalizedLemma) {
                    resolvedEntry = e
                    break
                }
            }
            if let resolvedEntry {
                entry = resolvedEntry
                resolution = LemmaResolution(originalQuery: query, lemma: resolvedEntry.word,
                                             matchedBy: .inflectedForm,
                                             candidates: candidates.map(\.lemma).uniqued())
            } else {
                resolution = LemmaResolution(originalQuery: query, lemma: candidates.first?.lemma,
                                             matchedBy: .inflectedForm, candidates: candidates.map(\.lemma).uniqued())
            }
        }

        // 3. 系统词典兜底（仅单个词/短语，非句子；在 actor 内调用同步 IPC）
        var systemDef: String?
        if entry == nil, shouldTrySystemDictionary(normalized) {
            systemDef = systemDefinition(for: query)
        }

        let ms = Int(Date().timeIntervalSince(started) * 1000)
        if entry == nil && systemDef == nil {
            resolution = LemmaResolution(originalQuery: query, lemma: resolution.lemma, matchedBy: .none, candidates: resolution.candidates)
        }
        let outcome = LookupOutcome(resolution: resolution, entry: entry, systemDefinition: systemDef, queryMilliseconds: ms)
        if query.count <= 120 {
            outcomeCache.setObject(OutcomeBox(outcome), forKey: query.lowercased() as NSString)
        }
        return outcome
    }

    /// 前缀搜索 + 释义子串搜索（词典中心用）。
    public func search(_ rawQuery: String, limit: Int = 40) async -> [WordEntry] {
        let q = rawQuery.trimmed
        guard !q.isEmpty else { return [] }
        let normalized = q.normalizedWordKey
        let escaped = escapeLike(normalized)
        let rows: [SQLiteRow]
        if let exactThenPrefix = try? connection.query("""
            SELECT * FROM dictionary_entries
            WHERE normalized_word LIKE ? ESCAPE '\\' OR definition_zh LIKE ? ESCAPE '\\'
            ORDER BY CASE WHEN normalized_word = ? THEN 0
                          WHEN normalized_word LIKE ? ESCAPE '\\' THEN 1
                          ELSE 2 END,
                     CASE WHEN bnc_rank IS NULL THEN 1 ELSE 0 END, bnc_rank, frq_rank
            LIMIT ?
            """, bind: [.text(escaped + "%"), .text("%" + escaped + "%"), .text(normalized), .text(escaped + "%"), .integer(Int64(limit))]) {
            rows = exactThenPrefix
        } else {
            rows = []
        }
        return rows.compactMap { mapEntry($0) }
    }

    public func entry(forNormalizedWord normalized: String) -> WordEntry? {
        try? fetchEntry(normalizedWord: normalized)
    }

    // MARK: Internal queries

    private struct FormCandidate {
        let lemma: String
        let normalizedLemma: String
    }

    private func fetchLemmas(forInflected normalized: String) throws -> [FormCandidate] {
        let rows = try connection.query("""
            SELECT lemma, normalized_lemma FROM word_forms
            WHERE normalized_inflected = ?
            ORDER BY lemma
            LIMIT 8
            """, bind: [.text(normalized)])
        return rows.compactMap { entry in
            guard let lemma = entry.string("lemma"), let normalizedLemma = entry.string("normalized_lemma") else { return nil }
            return FormCandidate(lemma: lemma, normalizedLemma: normalizedLemma)
        }
    }

    private func fetchEntry(normalizedWord: String) throws -> WordEntry? {
        if let cached = entryCache.object(forKey: normalizedWord as NSString) {
            return cached.entry
        }
        let rows = try connection.query("""
            SELECT * FROM dictionary_entries WHERE normalized_word = ? ORDER BY source_id LIMIT 1
            """, bind: [.text(normalizedWord)])
        guard let row = rows.first, let entry = mapEntry(row) else { return nil }
        entryCache.setObject(EntryBox(entry), forKey: normalizedWord as NSString)
        return entry
    }

    private func mapEntry(_ row: SQLiteRow) -> WordEntry? {
        guard let word = row.string("word"), let normalized = row.string("normalized_word") else { return nil }
        let sourceID = row.int("source_id") ?? 1
        let source = sourceMap[sourceID] ?? DictionarySourceInfo(packID: "ecdict-mini", name: "ECDICT", license: "MIT", attribution: "ECDICT")
        let tags = (row.string("exam_tags") ?? "")
            .split(separator: ",")
            .map { String($0).trimmed }
            .filter { !$0.isEmpty }
        let entryID = row.int("id") ?? 0
        return WordEntry(
            id: "\(source.packID):\(normalized)",
            word: word,
            normalizedWord: normalized,
            phoneticUS: row.string("phonetic_us"),
            phoneticUK: row.string("phonetic_uk"),
            definitionZH: row.string("definition_zh"),
            definitionEN: row.string("definition_en"),
            examTags: tags,
            collinsLevel: row.int("collins_level"),
            oxford3000: (row.int("oxford_3000") ?? 0) == 1,
            bncRank: row.int("bnc_rank"),
            frqRank: row.int("frq_rank"),
            source: source,
            relations: relations(forEntryID: entryID),
            exchangeRaw: row.string("exchange_raw"),
            examples: examples(for: normalized),
            collocations: collocations(for: normalized)
        )
    }

    private func relations(forEntryID entryID: Int) -> [WordRelation] {
        let rows = (try? connection.query(
            "SELECT relation_type, related_word FROM word_relations WHERE entry_id = ? ORDER BY relation_type, related_word LIMIT 24",
            bind: [.integer(Int64(entryID))]
        )) ?? []
        var result: [WordRelation] = []
        var seen = Set<String>()
        for row in rows {
            guard let typeRaw = row.string("relation_type"),
                  let type = WordRelation.RelationType(rawValue: typeRaw),
                  let word = row.string("related_word"), !word.isEmpty else { continue }
            let key = "\(typeRaw):\(word)"
            if seen.insert(key).inserted {
                result.append(WordRelation(type: type, word: word))
            }
        }
        return result
    }

    private func collocations(for normalizedWord: String) -> [String] {
        guard hasCollocationsTable else { return [] }
        let rows = (try? connection.query(
            "SELECT phrase FROM collocations WHERE entry_word = ? ORDER BY frequency DESC, length(phrase) ASC LIMIT 8",
            bind: [.text(normalizedWord)]
        )) ?? []
        return rows.compactMap { $0.string("phrase") }
    }

    private func examples(for normalizedWord: String) -> [WordExample] {
        // Rich examples table: Tatoeba + Wiktionary/Kaikki (+ optional future AI/user examples).
        if let rows = try? connection.query(
            "SELECT en, zh, source, COALESCE(category, '') AS category, COALESCE(license, '') AS license, COALESCE(author, '') AS author, COALESCE(pos, '') AS pos, COALESCE(is_ai_generated, 0) AS is_ai FROM examples WHERE word = ? ORDER BY COALESCE(is_ai_generated, 0) ASC, COALESCE(quality_score, 0) DESC, length(en) ASC LIMIT 12",
            bind: [.text(normalizedWord)]
        ) {
            return rows.compactMap { row in
                guard let en = row.string("en"), let zh = row.string("zh") else { return nil }
                return WordExample(
                    en: en,
                    zh: zh,
                    source: row.string("source") ?? "tatoeba-cmn",
                    category: nonEmpty(row.string("category")),
                    license: nonEmpty(row.string("license")),
                    author: nonEmpty(row.string("author")),
                    pos: nonEmpty(row.string("pos")),
                    isAIGenerated: row.int("is_ai") == 1
                )
            }
        }
        // Loaded lazily from optional legacy table so older dictionaries remain usable.
        guard hasExamplesTable else { return [] }
        let rows = (try? connection.query(
            "SELECT en, zh, source FROM example_sentences WHERE entry_word = ? ORDER BY length(en) ASC LIMIT 4",
            bind: [.text(normalizedWord)]
        )) ?? []
        return rows.compactMap { row in
            guard let en = row.string("en"), let zh = row.string("zh") else { return nil }
            return WordExample(en: en, zh: zh, source: row.string("source") ?? "tatoeba-cmn")
        }
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    private func shouldTrySystemDictionary(_ normalized: String) -> Bool {
        guard normalized.count <= 60, !normalized.isEmpty else { return false }
        let words = normalized.split(separator: " ")
        return words.count <= 4
    }

    private func systemDefinition(for query: String) -> String? {
        let ns = query as NSString
        guard ns.length > 0 else { return nil }
        guard let cf = DCSCopyTextDefinition(nil, query as CFString, CFRange(location: 0, length: ns.length)) else {
            return nil
        }
        let result = (cf.takeRetainedValue() as String).trimmed
        guard !result.isEmpty else { return nil }
        return result
    }

    public func glosses(for words: [String]) -> [String: String] {
        let normalized = Array(Set(words.map { $0.normalizedWordKey })).filter { !$0.isEmpty }
        guard !normalized.isEmpty else { return [:] }
        let placeholders = Array(repeating: "?", count: normalized.count).joined(separator: ",")
        let sql = "SELECT normalized_word, definition_zh FROM dictionary_entries WHERE normalized_word IN (\(placeholders)) ORDER BY source_id"
        guard let rows = try? connection.query(sql, bind: normalized.map { .text($0) }) else { return [:] }
        var result: [String: String] = [:]
        for row in rows {
            guard let word = row.string("normalized_word"), result[word] == nil,
                  let zh = row.string("definition_zh"), !zh.isEmpty else { continue }
            let groups = DictionaryDefinitionFormatter.parseChinese(zh)
            let sense = (groups.first?.senses.first ?? zh.replacingOccurrences(of: "\n", with: "；")).trimmed
            guard !sense.isEmpty else { continue }
            result[word] = sense.count > 18 ? String(sense.prefix(18)) + "…" : sense
        }
        return result
    }

    private func escapeLike(_ input: String) -> String {
        input
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }
}

private final class EntryBox {
    let entry: WordEntry
    init(_ entry: WordEntry) { self.entry = entry }
}

private final class OutcomeBox {
    let outcome: LookupOutcome
    init(_ outcome: LookupOutcome) { self.outcome = outcome }
}

private extension Array where Element == String {
    func uniqued() -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in self where !seen.contains(item) {
            seen.insert(item)
            out.append(item)
        }
        return out
    }
}
