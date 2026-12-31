import Foundation
import CoreServices

public struct WordSuggestion: Sendable, Equatable, Identifiable {
    public var id: String { word }
    public var word: String
    public var gloss: String

    public init(word: String, gloss: String) {
        self.word = word
        self.gloss = gloss
    }
}

/// 只读本地词典查询（内置词库 + 可选扩展）。所有 SQLite / 系统词典调用都在 actor 内串行执行，不占用主线程。
public actor DictionaryStore {
    private let connection: SQLiteConnection
    private var sourceMap: [Int: DictionarySourceInfo] = [:]
    private var allSources: [DictionarySourceInfo] = []
    private let hasExamplesTable: Bool
    private let hasCollocationsTable: Bool
    private let hasCollocationMeta: Bool
    private let collocationsPackConn: SQLiteConnection?
    // 只读词典在进程内不会变化，用 NSCache 缓存热点词条与完整查询结果，避免重复 SQL + 系统词典 IPC。
    private let entryCache = NSCache<NSString, EntryBox>()
    private let outcomeCache = NSCache<NSString, OutcomeBox>()
    private let glossCache = NSCache<NSString, NSString>()

    public init(path: String) throws {
        let conn = try SQLiteConnection(path: path, readonly: true)
        self.connection = conn
        entryCache.countLimit = 500
        outcomeCache.countLimit = 300
        glossCache.countLimit = 2000
        self.hasExamplesTable = ((try? conn.scalarInt("SELECT COUNT(*) AS v FROM sqlite_master WHERE type='table' AND name='example_sentences'")) ?? 0) > 0
        self.hasCollocationsTable = ((try? conn.scalarInt("SELECT COUNT(*) AS v FROM sqlite_master WHERE type='table' AND name='collocations'")) ?? 0) > 0
        let collocationColumns = (try? conn.query("PRAGMA table_info(collocations)"))?.compactMap { $0.string("name") } ?? []
        self.hasCollocationMeta = collocationColumns.contains("pos_group") && collocationColumns.contains("translation_zh")
        self.collocationsPackConn = Self.openCollocationsPack(near: path)
        let (map, list) = try Self.loadSources(from: conn)
        self.sourceMap = map
        self.allSources = list
    }

    private nonisolated static func openCollocationsPack(near dbPath: String) -> SQLiteConnection? {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let candidates: [URL] = [
            support?.appendingPathComponent("LexiFlow/Packs/collocations-v2.sqlite"),
            URL(fileURLWithPath: dbPath).deletingLastPathComponent().appendingPathComponent("packs/collocations-v2.sqlite")
        ].compactMap { $0 }
        for url in candidates where fm.fileExists(atPath: url.path) {
            if let packConn = try? SQLiteConnection(path: url.path, readonly: true),
               ((try? packConn.scalarInt("SELECT COUNT(*) AS v FROM sqlite_master WHERE type='table' AND name='collocations_v2'")) ?? 0) > 0 {
                return packConn
            }
        }
        return nil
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

    /// 前缀搜索 + 释义子串搜索（词典中心用）：英文优先 FTS5，中文/回退走 LIKE。
    public func search(_ rawQuery: String, limit: Int = 40) async -> [WordEntry] {
        let q = rawQuery.trimmed
        guard !q.isEmpty else { return [] }
        let normalized = q.normalizedWordKey
        let escaped = escapeLike(normalized)
        if normalized.range(of: "^[a-z0-9 ]+$", options: .regularExpression) != nil {
            let tokens = normalized.split(separator: " ").map(String.init).filter { !$0.isEmpty }
            if !tokens.isEmpty {
                let ftsQuery = tokens.map { "\($0)*" }.joined(separator: " AND ")
                if let ftsRows = try? connection.query("""
                    SELECT e.* FROM dictionary_entries e
                    JOIN dictionary_fts f ON f.rowid = e.id
                    WHERE dictionary_fts MATCH ?
                    ORDER BY CASE WHEN e.normalized_word = ? THEN 0
                                  WHEN e.normalized_word LIKE ? ESCAPE '\\' THEN 1
                                  ELSE 2 END,
                             CASE WHEN e.bnc_rank IS NULL THEN 1 ELSE 0 END, e.bnc_rank, e.frq_rank
                    LIMIT ?
                    """, bind: [.text(ftsQuery), .text(normalized), .text(escaped + "%"), .integer(Int64(limit))]),
                   !ftsRows.isEmpty {
                    let mapped = ftsRows.compactMap { mapEntry($0) }
                    if !mapped.isEmpty { return mapped }
                }
            }
        }
        let rows = (try? connection.query("""
            SELECT * FROM dictionary_entries
            WHERE normalized_word LIKE ? ESCAPE '\\' OR definition_zh LIKE ? ESCAPE '\\'
            ORDER BY CASE WHEN normalized_word = ? THEN 0
                          WHEN normalized_word LIKE ? ESCAPE '\\' THEN 1
                          ELSE 2 END,
                     CASE WHEN bnc_rank IS NULL THEN 1 ELSE 0 END, bnc_rank, frq_rank
            LIMIT ?
            """, bind: [.text(escaped + "%"), .text("%" + escaped + "%"), .text(normalized), .text(escaped + "%"), .integer(Int64(limit))])) ?? []
        return rows.compactMap { mapEntry($0) }
    }

    public func entry(forNormalizedWord normalized: String) -> WordEntry? {
        try? fetchEntry(normalizedWord: normalized)
    }

    /// 每日推荐高频词（按日期种子确定性偏移，返回带释义的高频词条）。
    public func featuredWords(limit: Int = 6, daySeed: Int = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1) -> [WordEntry] {
        let offset = max(0, (daySeed * 7) % 400)
        let rows = (try? connection.query("""
            SELECT * FROM dictionary_entries
            WHERE oxford3000 = 1 AND definition_zh IS NOT NULL AND TRIM(definition_zh) != ''
            ORDER BY CASE WHEN bnc_rank IS NULL THEN 1 ELSE 0 END, bnc_rank, id
            LIMIT ? OFFSET ?
            """, bind: [.integer(Int64(limit)), .integer(Int64(offset))])) ?? []
        return rows.compactMap { mapEntry($0) }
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
        let phonetic = pronunciationInfo(for: normalized, legacyUS: row.string("phonetic_us"), legacyUK: row.string("phonetic_uk"))
        let etymology = etymologyInfo(for: normalized)
        let collocationItems = collocationItems(for: normalized)
        return WordEntry(
            id: "\(source.packID):\(normalized)",
            word: word,
            normalizedWord: normalized,
            language: row.string("language") ?? "en",
            phoneticUS: phonetic.us,
            phoneticUK: phonetic.uk,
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
            collocations: collocationItems.map(\.phrase),
            collocationItems: collocationItems,
            etymology: etymology?.text,
            etymologySource: etymology?.source,
            phoneticSource: phonetic.source,
            dictionaryRoots: morphemeHints(for: normalized)
        )
    }

    private struct EtymologyInfo {
        let text: String
        let source: String
    }

    private func etymologyInfo(for normalized: String) -> EtymologyInfo? {
        guard let rows = try? connection.query(
            "SELECT etymology, source_name FROM etymologies WHERE normalized_word = ? LIMIT 1",
            bind: [.text(normalized)]
        ), let row = rows.first, let text = row.string("etymology"), !text.isEmpty else { return nil }
        return EtymologyInfo(text: text.trimmed, source: row.string("source_name") ?? "Wiktionary (Kaikki)")
    }

    private struct PhoneticInfo {
        let us: String?
        let uk: String?
        let source: String?
    }

    private func pronunciationInfo(for normalized: String, legacyUS: String?, legacyUK: String?) -> PhoneticInfo {
        guard let rows = try? connection.query(
            "SELECT accent, ipa, source_name FROM pronunciations WHERE normalized_word = ? ORDER BY CASE accent WHEN 'us' THEN 0 WHEN 'uk' THEN 1 ELSE 2 END",
            bind: [.text(normalized)]
        ), !rows.isEmpty else {
            return PhoneticInfo(us: legacyUS, uk: legacyUK, source: nil)
        }
        let usRow = rows.first(where: { $0.string("accent") == "us" })
        let ukRow = rows.first(where: { $0.string("accent") == "uk" })
        let genericRow = rows.first(where: { $0.string("accent") == "generic" })
        let usIPA = usRow?.string("ipa")
        let ukIPA = ukRow?.string("ipa")
        let genericIPA = genericRow?.string("ipa")
        let resolvedUS = (usIPA?.isEmpty == false ? usIPA : nil) ?? legacyUS ?? genericIPA
        let resolvedUK = (ukIPA?.isEmpty == false ? ukIPA : nil) ?? legacyUK
        var labels: [String] = []
        if let usRow {
            let name = usRow.string("source_name") ?? ""
            labels.append(name.contains("CMU") ? "CMUdict 美式音标" : "ipa-dict 美式音标")
        }
        if let ukRow {
            let name = ukRow.string("source_name") ?? ""
            labels.append(name.contains("ipa") ? "ipa-dict 英式音标" : "英式音标")
        }
        if let genericRow {
            _ = genericRow
            labels.append("ECDICT 通用音标")
        }
        let source = labels.isEmpty ? nil : "音标来源：" + labels.joined(separator: " + ")
        return PhoneticInfo(us: resolvedUS, uk: resolvedUK, source: source)
    }

    private func morphemeHints(for normalized: String) -> [RootAffix] {
        guard normalized.count >= 3,
              let rows = try? connection.query("SELECT affix, type, meaning, chinese FROM morphemes LIMIT 200") else { return [] }
        var hints: [RootAffix] = []
        for row in rows {
            guard let affix = row.string("affix"), let type = row.string("type"),
                  let meaning = row.string("meaning"), !meaning.isEmpty else { continue }
            let raw = affix.trimmingCharacters(in: CharacterSet(charactersIn: "-")).lowercased()
            guard raw.count >= 2, normalized.contains(raw), normalized.count > raw.count + 1 else { continue }
            let kind: RootAffix.Kind
            switch type {
            case "prefix": kind = .prefix
            case "suffix": kind = .suffix
            case "root": kind = .root
            default: kind = .note
            }
            let chinese = row.string("chinese") ?? ""
            let displayMeaning = chinese.isEmpty ? meaning : "\(chinese)（\(meaning)）"
            let text: String
            switch kind {
            case .prefix: text = "\(raw)-"
            case .suffix: text = "-\(raw)"
            default: text = raw
            }
            if !hints.contains(where: { $0.kind == kind && $0.text == text }) {
                hints.append(RootAffix(kind: kind, text: text, meaning: displayMeaning))
            }
            if hints.count >= 6 { break }
        }
        return hints
    }

    private func relations(forEntryID entryID: Int) -> [WordRelation] {
        let rows = (try? connection.query("""
            SELECT relation_type, related_word FROM word_relations
            WHERE entry_id = ?
            ORDER BY CASE relation_type
                WHEN 'synonym' THEN 0 WHEN 'antonym' THEN 1
                WHEN 'hypernym' THEN 2 WHEN 'hyponym' THEN 3
                WHEN 'similar' THEN 4 ELSE 5 END,
                related_word
            """, bind: [.integer(Int64(entryID))])) ?? []
        let caps: [WordRelation.RelationType: Int] = [
            .synonym: 18, .antonym: 10, .hypernym: 6, .hyponym: 6, .similar: 6, .derived: 6
        ]
        var counts: [WordRelation.RelationType: Int] = [:]
        var result: [WordRelation] = []
        var seen = Set<String>()
        for row in rows {
            guard let typeRaw = row.string("relation_type"),
                  let type = WordRelation.RelationType(rawValue: typeRaw),
                  let word = row.string("related_word"), !word.isEmpty else { continue }
            let key = "\(typeRaw):\(word)"
            guard seen.insert(key).inserted else { continue }
            let cap = caps[type] ?? 6
            guard counts[type, default: 0] < cap else { continue }
            counts[type, default: 0] += 1
            result.append(WordRelation(type: type, word: word))
        }
        return result
    }

    private func collocationItems(for normalizedWord: String) -> [WordCollocation] {
        // 优先读取独立扩展包 collocations-v2.sqlite
        if let packConn = collocationsPackConn {
            let rows = (try? packConn.query("""
                SELECT phrase, COALESCE(slot,'general') AS slot,
                       COALESCE(translation_zh,'') AS translation_zh,
                       zh_source, example_en, example_zh,
                       COALESCE(freq_tier, 2) AS freq_tier
                FROM collocations_v2
                WHERE normalized_word = ?
                ORDER BY freq_tier ASC, score DESC, length(phrase) ASC
                LIMIT 16
                """, bind: [.text(normalizedWord)])) ?? []
            let items = rows.compactMap { row -> WordCollocation? in
                guard let phrase = row.string("phrase"), !phrase.isEmpty else { return nil }
                let slot = row.string("slot") ?? "general"
                return WordCollocation(
                    posGroup: Self.slotDisplayTitle(slot),
                    phrase: phrase,
                    translation: row.string("translation_zh") ?? "",
                    slot: slot,
                    freqTier: row.int("freq_tier") ?? 2,
                    zhSource: row.string("zh_source"),
                    exampleEN: row.string("example_en"),
                    exampleZH: row.string("example_zh")
                )
            }
            if !items.isEmpty { return items }
        }

        guard hasCollocationsTable else { return [] }
        if hasCollocationMeta {
            let rows = (try? connection.query("""
                SELECT phrase, COALESCE(pos_group,'') AS pos_group, COALESCE(translation_zh,'') AS translation_zh
                FROM collocations
                WHERE entry_word = ?
                ORDER BY CASE pos_group WHEN 'V.' THEN 0 WHEN 'N.' THEN 1 WHEN 'Adj.' THEN 2
                         WHEN 'Adv.' THEN 3 WHEN 'Prep.' THEN 4 ELSE 5 END,
                         frequency DESC, length(phrase) ASC
                LIMIT 16
                """, bind: [.text(normalizedWord)])) ?? []
            let items = rows.enumerated().compactMap { idx, row -> WordCollocation? in
                guard let phrase = row.string("phrase"), !phrase.isEmpty else { return nil }
                let tier = idx < 3 ? 1 : (idx < 7 ? 2 : 3)
                return WordCollocation(
                    posGroup: row.string("pos_group") ?? "",
                    phrase: phrase,
                    translation: row.string("translation_zh") ?? "",
                    slot: row.string("pos_group") ?? "general",
                    freqTier: tier
                )
            }
            if !items.isEmpty { return items }
        }
        let rows = (try? connection.query(
            "SELECT phrase FROM collocations WHERE entry_word = ? ORDER BY frequency DESC, length(phrase) ASC LIMIT 8",
            bind: [.text(normalizedWord)]
        )) ?? []
        return rows.enumerated().compactMap { idx, row in
            row.string("phrase").map { WordCollocation(posGroup: "", phrase: $0, freqTier: idx < 2 ? 1 : 2) }
        }
    }

    private static func slotDisplayTitle(_ slot: String) -> String {
        switch slot {
        case "verb_obj": return "动词+"
        case "adv_adj": return "副词修饰"
        case "adj_noun": return "形容词+"
        case "prep": return "介词短语"
        case "noun_noun": return "名词组合"
        case "idiom": return "固定表达"
        default: return slot
        }
    }

    /// 在英文句子/段落中自动识别本地搭配库命中的地道搭配。
    public func matchCollocations(in sentence: String, limit: Int = 6) -> [WordCollocation] {
        let lowered = sentence.lowercased()
        let tokens = lowered.split { !($0.isLetter || $0 == "'" || $0 == "-") }.map(String.init)
        guard tokens.count >= 2 else { return [] }

        var seen = Set<String>()
        var matched: [WordCollocation] = []
        let candidateWords = Array(Set(tokens.filter { $0.count >= 3 })).prefix(20)

        for token in candidateWords {
            let items = collocationItems(for: token)
            for item in items {
                let p = item.phrase.lowercased()
                guard p.contains(" "), lowered.contains(p), !seen.contains(p) else { continue }
                seen.insert(p)
                matched.append(item)
                if matched.count >= limit { return matched }
            }
        }
        return matched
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
        var result: [String: String] = [:]
        var missing: [String] = []
        for word in normalized {
            if let cached = glossCache.object(forKey: word as NSString) {
                let s = cached as String
                if !s.isEmpty { result[word] = s }
            } else {
                missing.append(word)
            }
        }
        guard !missing.isEmpty else { return result }
        let placeholders = Array(repeating: "?", count: missing.count).joined(separator: ",")
        let sql = "SELECT normalized_word, definition_zh FROM dictionary_entries WHERE normalized_word IN (\(placeholders)) ORDER BY source_id"
        guard let rows = try? connection.query(sql, bind: missing.map { .text($0) }) else { return result }
        var fetched: [String: String] = [:]
        for row in rows {
            guard let word = row.string("normalized_word"), fetched[word] == nil,
                  let zh = row.string("definition_zh"), !zh.isEmpty else { continue }
            let groups = DictionaryDefinitionFormatter.parseChinese(zh)
            let sense = (groups.first?.senses.first ?? zh.replacingOccurrences(of: "\n", with: "；")).trimmed
            guard !sense.isEmpty else { continue }
            let compact = sense.count > 18 ? String(sense.prefix(18)) + "…" : sense
            fetched[word] = compact
            result[word] = compact
            glossCache.setObject(compact as NSString, forKey: word as NSString)
        }
        for word in missing where fetched[word] == nil {
            glossCache.setObject("" as NSString, forKey: word as NSString)
        }
        return result
    }

    /// 毫秒级前缀联想（用于翻译输入框打字实时匹配）。
    public func suggest(prefix rawPrefix: String, limit: Int = 7) -> [WordSuggestion] {
        let key = rawPrefix.trimmed.normalizedWordKey
        guard !key.isEmpty, key.count <= 28, !key.contains(" "), !key.contains("\n") else { return [] }
        let escaped = escapeLike(key) + "%"
        let sql = """
            SELECT word, COALESCE(definition_zh, '') AS definition_zh
            FROM dictionary_entries
            WHERE normalized_word LIKE ? ESCAPE '\\'
            ORDER BY CASE WHEN normalized_word = ? THEN 0 ELSE 1 END,
                     oxford_3000 DESC,
                     COALESCE(frq_rank, 999999) ASC,
                     length(word) ASC
            LIMIT ?
            """
        guard let rows = try? connection.query(sql, bind: [.text(escaped), .text(key), .integer(Int64(limit))]) else {
            return []
        }
        var seen = Set<String>()
        var out: [WordSuggestion] = []
        for row in rows {
            guard let word = row.string("word"), !word.isEmpty else { continue }
            let lower = word.lowercased()
            guard seen.insert(lower).inserted else { continue }
            let rawZH = row.string("definition_zh") ?? ""
            let firstSense = (DictionaryDefinitionFormatter.parseChinese(rawZH).first?.senses.first
                              ?? rawZH.replacingOccurrences(of: "\n", with: "；")).trimmed
            let compact = firstSense.count > 26 ? String(firstSense.prefix(26)) + "…" : firstSense
            out.append(WordSuggestion(word: word, gloss: compact))
        }
        return out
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
