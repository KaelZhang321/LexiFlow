import Foundation
import CryptoKit

public enum VocabFilter: String, Sendable, CaseIterable {
    case active, today, due, mastered, archived, all

    public var title: String {
        switch self {
        case .active: return "学习中"
        case .today: return "今日新增"
        case .due: return "待复习"
        case .mastered: return "已掌握"
        case .archived: return "已归档"
        case .all: return "全部"
        }
    }
}

public struct TranslationHistoryItem: Sendable, Equatable, Identifiable {
    public var id: String
    public var sourceLang: String
    public var targetLang: String
    public var engine: String
    public var sourceText: String
    public var resultText: String
    public var createdAt: Date
    public var lastUsedAt: Date

    public init(id: String, sourceLang: String, targetLang: String, engine: String,
                sourceText: String, resultText: String, createdAt: Date, lastUsedAt: Date) {
        self.id = id
        self.sourceLang = sourceLang
        self.targetLang = targetLang
        self.engine = engine
        self.sourceText = sourceText
        self.resultText = resultText
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
    }
}

public struct LookupInfo: Sendable, Equatable {
    public var existsInVocab: Bool
    public var lookupCount: Int
    public var vocabID: String?
}

public struct CollectRequest: Sendable {
    public var word: String
    public var lemma: String
    public var normalizedLemma: String
    public var phonetic: String?
    public var context: String?
    public var contextTranslation: String?
    public var sourceApp: String?
    public var sourceBundleID: String?
    public var sourceRef: String?
    public var tags: [String]
    public var now: Date

    public init(word: String, lemma: String, normalizedLemma: String? = nil, phonetic: String? = nil,
                context: String? = nil, contextTranslation: String? = nil,
                sourceApp: String? = nil, sourceBundleID: String? = nil, sourceRef: String? = nil,
                tags: [String] = [], now: Date = Date()) {
        self.word = word
        self.lemma = lemma
        self.normalizedLemma = (normalizedLemma ?? lemma).normalizedWordKey
        self.phonetic = phonetic
        self.context = context
        self.contextTranslation = contextTranslation
        self.sourceApp = sourceApp
        self.sourceBundleID = sourceBundleID
        self.sourceRef = sourceRef
        self.tags = tags
        self.now = now
    }
}

public struct CollectOutcome: Sendable, Equatable {
    public var isNew: Bool
    public var vocabID: String
    public var contextAdded: Bool
    public var lookupCount: Int
}

public struct CSVImportSummary: Sendable, Equatable {
    public var added: Int = 0
    public var merged: Int = 0
    public var contextsAdded: Int = 0
    public var skipped: Int = 0
}

public struct RestoreBackupResult: Sendable, Equatable {
    public var vocabCount: Int
    public var autoBackupURL: URL

    public init(vocabCount: Int, autoBackupURL: URL) {
        self.vocabCount = vocabCount
        self.autoBackupURL = autoBackupURL
    }
}

/// 用户学习数据库（SQLite，可写）。所有 I/O 在 actor 内串行执行。
public actor UserStore {
    private var connection: SQLiteConnection
    public let path: String

    private static let schemaVersion = 4

    public init(path: String) throws {
        self.path = path
        let directory = URL(fileURLWithPath: path).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let conn = try SQLiteConnection(path: path)
        self.connection = conn
        try conn.execute("PRAGMA journal_mode=WAL")
        try conn.execute("PRAGMA synchronous=NORMAL")
        try conn.execute("PRAGMA foreign_keys=ON")
        try conn.execute("PRAGMA busy_timeout=3000")
        try conn.execute("PRAGMA cache_size=-8000")
        try Self.migrate(conn)
        try Self.checkIntegrity(conn)
    }

    /// 打开数据库；若磁盘文件损坏（quick_check 失败/解码失败），先备份为 `.corrupt-<时间戳>` 再初始化安全空库。
    public static func openRecovering(path: String) throws -> UserStore {
        do {
            return try UserStore(path: path)
        } catch let error as LexiError {
            if case .storageCorrupted = error {
                archiveCorruptFiles(at: path)
                return try UserStore(path: path)
            }
            throw error
        } catch is SQLiteError {
            // 磁盘文件不是合法 SQLite 数据库：先备份原文件，再初始化安全空库
            archiveCorruptFiles(at: path)
            return try UserStore(path: path)
        }
    }

    private static func archiveCorruptFiles(at path: String) {
        let fm = FileManager.default
        let formatter = ISO8601DateFormatter()
        let stamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        for suffix in ["", "-wal", "-shm"] {
            let source = path + suffix
            guard fm.fileExists(atPath: source) else { continue }
            let destination = path + ".corrupt-\(stamp)" + suffix
            try? fm.moveItem(atPath: source, toPath: destination)
        }
    }

    // MARK: Schema

    private static func migrate(_ conn: SQLiteConnection) throws {
        let versionRows = try conn.query("PRAGMA user_version")
        let version = versionRows.first?.int("user_version") ?? 0
        if version > schemaVersion {
            throw LexiError.migrationFailed(from: version, to: schemaVersion)
        }
        if version == 0 {
            try conn.transaction {
                for statement in schemaStatements { try conn.execute(statement) }
                try conn.execute(Self.userExamplesSchema)
                try conn.execute("PRAGMA user_version = \(schemaVersion)")
            }
            return
        }
        if version < 3 {
            // v1/v2 → v3：扩展 review_logs.mode 以支持拼写 / 听写 / 口语 / 选择测试。
            try conn.execute("PRAGMA foreign_keys=OFF")
            try conn.transaction {
                try conn.execute("""
                    CREATE TABLE review_logs_v2 (
                        id TEXT PRIMARY KEY,
                        vocab_id TEXT NOT NULL REFERENCES vocab_items(id) ON DELETE CASCADE,
                        rating INTEGER NOT NULL CHECK (rating BETWEEN 1 AND 4),
                        mode TEXT NOT NULL CHECK (mode IN ('flashcard','cloze','spelling','listening','speaking','choice')),
                        duration_ms INTEGER,
                        was_new INTEGER NOT NULL DEFAULT 0,
                        scheduled_days_after INTEGER,
                        stability_after REAL,
                        reviewed_at INTEGER NOT NULL
                    )
                    """)
                try conn.execute("""
                    INSERT INTO review_logs_v2 (id, vocab_id, rating, mode, duration_ms, was_new, scheduled_days_after, stability_after, reviewed_at)
                    SELECT id, vocab_id, rating, mode, duration_ms, was_new, scheduled_days_after, stability_after, reviewed_at FROM review_logs
                    """)
                try conn.execute("DROP TABLE review_logs")
                try conn.execute("ALTER TABLE review_logs_v2 RENAME TO review_logs")
                try conn.execute("CREATE INDEX IF NOT EXISTS idx_review_logs_time ON review_logs(reviewed_at)")
                try conn.execute("CREATE INDEX IF NOT EXISTS idx_review_logs_vocab ON review_logs(vocab_id, reviewed_at DESC)")
                try conn.execute("PRAGMA user_version = 3")
            }
            try conn.execute("PRAGMA foreign_keys=ON")
        }
        if version < 4 {
            try conn.transaction {
                try conn.execute(Self.userExamplesSchema)
                try conn.execute("PRAGMA user_version = 4")
            }
        }
    }

    private static let userExamplesSchema = """
    CREATE TABLE IF NOT EXISTS user_examples (
        id TEXT PRIMARY KEY,
        word TEXT NOT NULL,
        normalized_word TEXT NOT NULL,
        sentence TEXT NOT NULL,
        translation TEXT,
        source TEXT NOT NULL,
        license TEXT,
        created_at INTEGER NOT NULL,
        UNIQUE(normalized_word, sentence)
    );
    CREATE INDEX IF NOT EXISTS idx_user_examples_word ON user_examples(normalized_word);
    """

    private static func checkIntegrity(_ conn: SQLiteConnection) throws {
        let rows = try conn.query("PRAGMA quick_check")
        let value = rows.first?.allKeys.first.flatMap { rows.first?.string($0) } ?? ""
        if value.lowercased() != "ok" {
            throw LexiError.storageCorrupted("quick_check: \(value)")
        }
    }

    private static let schemaStatements: [String] = [
        """
        CREATE TABLE IF NOT EXISTS vocab_items (
            id TEXT PRIMARY KEY,
            word TEXT NOT NULL,
            lemma TEXT NOT NULL,
            normalized_lemma TEXT NOT NULL UNIQUE,
            phonetic TEXT,
            custom_note TEXT NOT NULL DEFAULT '',
            tags TEXT NOT NULL DEFAULT '[]',
            lookup_count INTEGER NOT NULL DEFAULT 0,
            last_lookup_at INTEGER,
            priority_boost REAL NOT NULL DEFAULT 0.0,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            is_archived INTEGER NOT NULL DEFAULT 0,
            archived_at INTEGER,
            deleted_at INTEGER
        )
        """,
        "CREATE INDEX IF NOT EXISTS idx_vocab_created ON vocab_items(created_at DESC)",
        "CREATE INDEX IF NOT EXISTS idx_vocab_lookup ON vocab_items(last_lookup_at DESC)",
        """
        CREATE TABLE IF NOT EXISTS vocab_contexts (
            id TEXT PRIMARY KEY,
            vocab_id TEXT NOT NULL REFERENCES vocab_items(id) ON DELETE CASCADE,
            sentence TEXT NOT NULL,
            sentence_hash TEXT NOT NULL,
            sentence_translation TEXT,
            source_app TEXT,
            source_bundle_id TEXT,
            source_ref TEXT,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            deleted_at INTEGER,
            UNIQUE (vocab_id, sentence_hash)
        )
        """,
        "CREATE INDEX IF NOT EXISTS idx_contexts_vocab ON vocab_contexts(vocab_id, created_at DESC)",
        """
        CREATE TABLE IF NOT EXISTS fsrs_cards (
            vocab_id TEXT PRIMARY KEY REFERENCES vocab_items(id) ON DELETE CASCADE,
            state INTEGER NOT NULL DEFAULT 0,
            stability REAL NOT NULL DEFAULT 0.0,
            difficulty REAL NOT NULL DEFAULT 0.0,
            elapsed_days INTEGER NOT NULL DEFAULT 0,
            scheduled_days INTEGER NOT NULL DEFAULT 0,
            reps INTEGER NOT NULL DEFAULT 0,
            lapses INTEGER NOT NULL DEFAULT 0,
            due_at INTEGER NOT NULL,
            last_review_at INTEGER,
            updated_at INTEGER NOT NULL
        )
        """,
        "CREATE INDEX IF NOT EXISTS idx_cards_due ON fsrs_cards(state, due_at)",
        """
        CREATE TABLE IF NOT EXISTS review_logs (
            id TEXT PRIMARY KEY,
            vocab_id TEXT NOT NULL REFERENCES vocab_items(id) ON DELETE CASCADE,
            rating INTEGER NOT NULL CHECK (rating BETWEEN 1 AND 4),
            mode TEXT NOT NULL CHECK (mode IN ('flashcard','cloze','spelling','listening','speaking','choice')),
            duration_ms INTEGER,
            was_new INTEGER NOT NULL DEFAULT 0,
            scheduled_days_after INTEGER,
            stability_after REAL,
            reviewed_at INTEGER NOT NULL
        )
        """,
        "CREATE INDEX IF NOT EXISTS idx_review_logs_time ON review_logs(reviewed_at)",
        "CREATE INDEX IF NOT EXISTS idx_review_logs_vocab ON review_logs(vocab_id, reviewed_at DESC)",
        """
        CREATE TABLE IF NOT EXISTS lookup_logs (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            query TEXT NOT NULL,
            normalized_lemma TEXT,
            query_type TEXT NOT NULL,
            source_app TEXT,
            created_at INTEGER NOT NULL
        )
        """,
        "CREATE INDEX IF NOT EXISTS idx_lookup_time ON lookup_logs(created_at DESC)",
        "CREATE INDEX IF NOT EXISTS idx_lookup_lemma ON lookup_logs(normalized_lemma)",
        """
        CREATE TABLE IF NOT EXISTS saved_sentences (
            id TEXT PRIMARY KEY,
            text TEXT NOT NULL,
            text_hash TEXT NOT NULL UNIQUE,
            translation TEXT,
            source_lang TEXT,
            target_lang TEXT,
            source_app TEXT,
            source_ref TEXT,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            deleted_at INTEGER
        )
        """,
        """
        CREATE TABLE IF NOT EXISTS translation_cache (
            cache_key TEXT PRIMARY KEY,
            source_lang TEXT,
            target_lang TEXT,
            engine TEXT NOT NULL,
            source_text TEXT NOT NULL,
            result_text TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            last_used_at INTEGER NOT NULL
        )
        """,
        """
        CREATE TABLE IF NOT EXISTS ai_cache (
            id TEXT PRIMARY KEY,
            cache_key TEXT NOT NULL UNIQUE,
            task_type TEXT NOT NULL,
            model TEXT NOT NULL,
            source_hash TEXT NOT NULL,
            result_markdown TEXT NOT NULL,
            created_at INTEGER NOT NULL
        )
        """,
        """
        CREATE TABLE IF NOT EXISTS app_meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        )
        """
    ]

    // MARK: Serialization helpers

    private static func unix(_ date: Date) -> Int64 {
        Int64(date.timeIntervalSince1970)
    }

    private static func date(_ value: SQLValue) -> Date? {
        guard let seconds = value.int64Value else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    private static func encodeTags(_ tags: [String]) -> String {
        guard let data = try? JSONEncoder().encode(tags), let string = String(data: data, encoding: .utf8) else { return "[]" }
        return string
    }

    private static func decodeTags(_ raw: String?) -> [String] {
        guard let raw, let data = raw.data(using: .utf8),
              let tags = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return tags
    }

    private static func sentenceHash(_ sentence: String) -> String {
        let normalized = sentence.precomposedStringWithCanonicalMapping
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        let digest = SHA256.hash(data: Data(normalized.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func mapVocab(_ row: SQLiteRow) -> VocabItem? {
        guard let id = row.string("id"), let word = row.string("word"),
              let lemma = row.string("lemma"), let normalized = row.string("normalized_lemma"),
              let createdAt = Self.date(row["created_at"]), let updatedAt = Self.date(row["updated_at"]) else { return nil }
        return VocabItem(
            id: id,
            word: word,
            lemma: lemma,
            normalizedLemma: normalized,
            phonetic: row.string("phonetic"),
            customNote: row.string("custom_note") ?? "",
            tags: Self.decodeTags(row.string("tags")),
            lookupCount: row.int("lookup_count") ?? 0,
            lastLookupAt: Self.date(row["last_lookup_at"]),
            priorityBoost: row.double("priority_boost") ?? 0,
            createdAt: createdAt,
            updatedAt: updatedAt,
            isArchived: (row.int("is_archived") ?? 0) == 1
        )
    }

    private func mapContext(_ row: SQLiteRow) -> VocabContext? {
        guard let id = row.string("id"), let vocabID = row.string("vocab_id"),
              let sentence = row.string("sentence"), let createdAt = Self.date(row["created_at"]) else { return nil }
        return VocabContext(
            id: id,
            vocabID: vocabID,
            sentence: sentence,
            sentenceTranslation: row.string("sentence_translation"),
            sourceApp: row.string("source_app"),
            sourceBundleID: row.string("source_bundle_id"),
            sourceRef: row.string("source_ref"),
            createdAt: createdAt
        )
    }

    private func mapCard(_ row: SQLiteRow, vocabID: String) -> CardSnapshot {
        CardSnapshot(
            state: row.int("state") ?? 0,
            stability: row.double("stability") ?? 0,
            difficulty: row.double("difficulty") ?? 0,
            elapsedDays: row.int("elapsed_days") ?? 0,
            scheduledDays: row.int("scheduled_days") ?? 0,
            reps: row.int("reps") ?? 0,
            lapses: row.int("lapses") ?? 0,
            dueAt: Self.date(row["due_at"]) ?? Date(),
            lastReviewAt: Self.date(row["last_review_at"])
        )
    }

    // MARK: Lookups

    @discardableResult
    public func recordLookup(query: String, normalizedLemma: String?, queryType: String,
                             sourceApp: String?, now: Date = Date()) throws -> Int {
        let trimmed = String(query.trimmed.prefix(500))
        try connection.execute(
            "INSERT INTO lookup_logs (query, normalized_lemma, query_type, source_app, created_at) VALUES (?, ?, ?, ?, ?)",
            bind: [.text(trimmed), normalizedLemma.map { .text($0) } ?? .null, .text(queryType),
                   sourceApp.map { .text($0) } ?? .null, .integer(Self.unix(now))]
        )
        guard let normalizedLemma, !normalizedLemma.isEmpty else { return 0 }
        let count = try countLookupsUnsafe(normalizedLemma: normalizedLemma)
        let boost = ReviewMath.priorityBoost(lookupCount: count)
        try connection.execute(
            "UPDATE vocab_items SET lookup_count = MAX(lookup_count, ?), last_lookup_at = ?, priority_boost = ?, updated_at = ? WHERE normalized_lemma = ? AND deleted_at IS NULL",
            bind: [.integer(Int64(count)), .integer(Self.unix(now)), .real(boost), .integer(Self.unix(now)), .text(normalizedLemma)]
        )
        return count
    }

    public func lookupInfo(normalizedLemma: String) throws -> LookupInfo {
        let count = try countLookupsUnsafe(normalizedLemma: normalizedLemma)
        let rows = try connection.query(
            "SELECT id, lookup_count FROM vocab_items WHERE normalized_lemma = ? AND deleted_at IS NULL LIMIT 1",
            bind: [.text(normalizedLemma)]
        )
        if let row = rows.first {
            return LookupInfo(existsInVocab: true, lookupCount: max(count, row.int("lookup_count") ?? 0), vocabID: row.string("id"))
        }
        return LookupInfo(existsInVocab: false, lookupCount: count, vocabID: nil)
    }

    private func countLookupsUnsafe(normalizedLemma: String) throws -> Int {
        try connection.query("SELECT COUNT(*) AS v FROM lookup_logs WHERE normalized_lemma = ?",
                             bind: [.text(normalizedLemma)]).first?.int("v") ?? 0
    }

    // MARK: Collect / Vocabulary CRUD

    public func collect(_ request: CollectRequest) throws -> CollectOutcome {
        let now = request.now
        let normalized = request.normalizedLemma.isEmpty ? request.lemma.normalizedWordKey : request.normalizedLemma
        var outcome = CollectOutcome(isNew: false, vocabID: "", contextAdded: false, lookupCount: 0)

        try connection.transaction {
            let logCount = try countLookupsUnsafe(normalizedLemma: normalized)
            let existingRows = try connection.query("SELECT * FROM vocab_items WHERE normalized_lemma = ? LIMIT 1", bind: [.text(normalized)])
            let existing = existingRows.first
            let vocabID: String

            if let existing, existing["deleted_at"] == .null {
                vocabID = existing.string("id") ?? UUID().uuidString
                let oldCount = existing.int("lookup_count") ?? 0
                let newCount = max(max(1, logCount), oldCount)
                let boost = ReviewMath.priorityBoost(lookupCount: newCount)
                var sets = ["lookup_count = ?", "priority_boost = ?", "updated_at = ?"]
                var binds: [SQLValue] = [.integer(Int64(newCount)), .real(boost), .integer(Self.unix(now))]
                if existing.string("phonetic") == nil, let phonetic = request.phonetic, !phonetic.isEmpty {
                    sets.append("phonetic = ?"); binds.append(.text(phonetic))
                }
                binds.append(.text(vocabID))
                try connection.execute("UPDATE vocab_items SET \(sets.joined(separator: ", ")) WHERE id = ?", bind: binds)
                outcome = CollectOutcome(isNew: false, vocabID: vocabID, contextAdded: false, lookupCount: newCount)
            } else if let existing {
                // 复用软删除记录
                vocabID = existing.string("id") ?? UUID().uuidString
                let newCount = max(1, logCount)
                let boost = ReviewMath.priorityBoost(lookupCount: newCount)
                try connection.execute("""
                    UPDATE vocab_items SET word = ?, lemma = ?, phonetic = ?, lookup_count = ?, priority_boost = ?,
                    last_lookup_at = ?, updated_at = ?, is_archived = 0, archived_at = NULL, deleted_at = NULL
                    WHERE id = ?
                    """, bind: [.text(request.word), .text(request.lemma), request.phonetic.map { .text($0) } ?? .null,
                               .integer(Int64(newCount)), .real(boost), .integer(Self.unix(now)), .integer(Self.unix(now)), .text(vocabID)])
                outcome = CollectOutcome(isNew: true, vocabID: vocabID, contextAdded: false, lookupCount: newCount)
            } else {
                vocabID = UUID().uuidString
                let newCount = max(1, logCount)
                let boost = ReviewMath.priorityBoost(lookupCount: newCount)
                try connection.execute("""
                    INSERT INTO vocab_items
                    (id, word, lemma, normalized_lemma, phonetic, custom_note, tags, lookup_count, last_lookup_at,
                     priority_boost, created_at, updated_at, is_archived)
                    VALUES (?, ?, ?, ?, ?, '', ?, ?, ?, ?, ?, ?, 0)
                    """, bind: [.text(vocabID), .text(request.word), .text(request.lemma), .text(normalized),
                               request.phonetic.map { .text($0) } ?? .null, .text(Self.encodeTags(request.tags)),
                               .integer(Int64(newCount)), .integer(Self.unix(now)), .real(boost),
                               .integer(Self.unix(now)), .integer(Self.unix(now))])
                outcome = CollectOutcome(isNew: true, vocabID: vocabID, contextAdded: false, lookupCount: newCount)
            }

            // 确保 FSRS 卡片存在
            try connection.execute("""
                INSERT OR IGNORE INTO fsrs_cards (vocab_id, state, stability, difficulty, elapsed_days, scheduled_days, reps, lapses, due_at, updated_at)
                VALUES (?, 0, 0, 0, 0, 0, 0, 0, ?, ?)
                """, bind: [.text(vocabID), .integer(Self.unix(now)), .integer(Self.unix(now))])

            if let context = request.context?.trimmed, !context.isEmpty {
                let hash = Self.sentenceHash(context)
                let dup = try connection.query(
                    "SELECT id FROM vocab_contexts WHERE vocab_id = ? AND sentence_hash = ? AND deleted_at IS NULL LIMIT 1",
                    bind: [.text(vocabID), .text(hash)]
                )
                if dup.isEmpty {
                    try connection.execute("""
                        INSERT INTO vocab_contexts
                        (id, vocab_id, sentence, sentence_hash, sentence_translation, source_app, source_bundle_id, source_ref, created_at, updated_at)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """, bind: [.text(UUID().uuidString), .text(vocabID), .text(context), .text(hash),
                                   request.contextTranslation.map { .text($0) } ?? .null,
                                   request.sourceApp.map { .text($0) } ?? .null,
                                   request.sourceBundleID.map { .text($0) } ?? .null,
                                   request.sourceRef.map { .text($0) } ?? .null,
                                   .integer(Self.unix(now)), .integer(Self.unix(now))])
                    outcome.contextAdded = true
                }
            }
        }
        return outcome
    }

    public func fetchVocab(search: String = "", filter: VocabFilter = .active, limit: Int = 500,
                           now: Date = Date()) throws -> [VocabItem] {
        var sql = "SELECT * FROM vocab_items WHERE deleted_at IS NULL"
        var binds: [SQLValue] = []
        switch filter {
        case .active:
            sql += " AND is_archived = 0"
        case .today:
            let start = ReviewMath.logicalDayStart(for: now)
            sql += " AND is_archived = 0 AND created_at >= ?"
            binds.append(.integer(Int64(start.timeIntervalSince1970)))
        case .due:
            sql += " AND is_archived = 0 AND EXISTS (SELECT 1 FROM fsrs_cards c WHERE c.vocab_id = vocab_items.id AND c.state != 0 AND c.due_at <= ?)"
            binds.append(.integer(Int64(now.timeIntervalSince1970)))
        case .mastered:
            sql += " AND is_archived = 0 AND EXISTS (SELECT 1 FROM fsrs_cards c WHERE c.vocab_id = vocab_items.id AND c.state = 2 AND c.scheduled_days >= 21 AND c.stability >= 10)"
        case .archived:
            sql += " AND is_archived = 1"
        case .all:
            break
        }
        let query = search.trimmed
        if !query.isEmpty {
            let pattern = "%\(escapeLike(query.lowercased()))%"
            sql += " AND (LOWER(lemma) LIKE ? ESCAPE '\\' OR LOWER(custom_note) LIKE ? ESCAPE '\\' OR LOWER(tags) LIKE ? ESCAPE '\\')"
            binds.append(.text(pattern)); binds.append(.text(pattern)); binds.append(.text(pattern))
        }
        sql += " ORDER BY created_at DESC LIMIT ?"
        binds.append(.integer(Int64(limit)))
        return try connection.query(sql, bind: binds).compactMap { mapVocab($0) }
    }

    public func fetchVocabItem(id: String) throws -> VocabItem? {
        try connection.query("SELECT * FROM vocab_items WHERE id = ? AND deleted_at IS NULL LIMIT 1", bind: [.text(id)])
            .first.flatMap { mapVocab($0) }
    }

    public func contexts(for vocabID: String, limit: Int = 50) throws -> [VocabContext] {
        try connection.query(
            "SELECT * FROM vocab_contexts WHERE vocab_id = ? AND deleted_at IS NULL ORDER BY created_at DESC LIMIT ?",
            bind: [.text(vocabID), .integer(Int64(limit))]
        ).compactMap { mapContext($0) }
    }

    public func addContext(vocabID: String, sentence: String, translation: String? = nil,
                           sourceApp: String? = nil, sourceBundleID: String? = nil, sourceRef: String? = nil,
                           now: Date = Date()) throws -> VocabContext? {
        let trimmed = sentence.trimmed
        guard !trimmed.isEmpty else { return nil }
        let hash = Self.sentenceHash(trimmed)
        let existing = try connection.query(
            "SELECT * FROM vocab_contexts WHERE vocab_id = ? AND sentence_hash = ? AND deleted_at IS NULL LIMIT 1",
            bind: [.text(vocabID), .text(hash)]
        ).first
        if let existing { return mapContext(existing) }
        let id = UUID().uuidString
        try connection.execute("""
            INSERT INTO vocab_contexts
            (id, vocab_id, sentence, sentence_hash, sentence_translation, source_app, source_bundle_id, source_ref, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, bind: [.text(id), .text(vocabID), .text(trimmed), .text(hash),
                       translation.map { .text($0) } ?? .null, sourceApp.map { .text($0) } ?? .null,
                       sourceBundleID.map { .text($0) } ?? .null, sourceRef.map { .text($0) } ?? .null,
                       .integer(Self.unix(now)), .integer(Self.unix(now))])
        return try connection.query("SELECT * FROM vocab_contexts WHERE id = ? LIMIT 1", bind: [.text(id)]).first.flatMap { mapContext($0) }
    }

    public func deleteContext(id: String, now: Date = Date()) throws {
        try connection.execute("UPDATE vocab_contexts SET deleted_at = ?, updated_at = ? WHERE id = ?",
                               bind: [.integer(Self.unix(now)), .integer(Self.unix(now)), .text(id)])
    }

    public func updateNote(vocabID: String, note: String, now: Date = Date()) throws {
        try connection.execute("UPDATE vocab_items SET custom_note = ?, updated_at = ? WHERE id = ? AND deleted_at IS NULL",
                               bind: [.text(note), .integer(Self.unix(now)), .text(vocabID)])
    }

    public func updateTags(vocabID: String, tags: [String], now: Date = Date()) throws {
        let cleaned = tags.map { $0.trimmed }.filter { !$0.isEmpty }
        try connection.execute("UPDATE vocab_items SET tags = ?, updated_at = ? WHERE id = ? AND deleted_at IS NULL",
                               bind: [.text(Self.encodeTags(cleaned)), .integer(Self.unix(now)), .text(vocabID)])
    }

    public func setArchived(vocabID: String, archived: Bool, now: Date = Date()) throws {
        try connection.execute("UPDATE vocab_items SET is_archived = ?, archived_at = ?, updated_at = ? WHERE id = ? AND deleted_at IS NULL",
                               bind: [.integer(archived ? 1 : 0), archived ? .integer(Self.unix(now)) : .null,
                                      .integer(Self.unix(now)), .text(vocabID)])
    }

    public func deleteVocab(vocabID: String, now: Date = Date()) throws {
        try connection.execute("UPDATE vocab_items SET deleted_at = ?, updated_at = ? WHERE id = ?",
                               bind: [.integer(Self.unix(now)), .integer(Self.unix(now)), .text(vocabID)])
    }

    public func restoreVocab(vocabID: String, now: Date = Date()) throws {
        try connection.execute("UPDATE vocab_items SET deleted_at = NULL, updated_at = ? WHERE id = ?",
                               bind: [.integer(Self.unix(now)), .text(vocabID)])
    }

    public func batchSetArchived(vocabIDs: [String], archived: Bool, now: Date = Date()) throws {
        guard !vocabIDs.isEmpty else { return }
        try connection.transaction {
            for id in vocabIDs {
                try setArchived(vocabID: id, archived: archived, now: now)
            }
        }
    }

    public func batchDeleteVocab(vocabIDs: [String], now: Date = Date()) throws {
        guard !vocabIDs.isEmpty else { return }
        try connection.transaction {
            for id in vocabIDs {
                try deleteVocab(vocabID: id, now: now)
            }
        }
    }

    public func batchRestoreVocab(vocabIDs: [String], now: Date = Date()) throws {
        guard !vocabIDs.isEmpty else { return }
        try connection.transaction {
            for id in vocabIDs {
                try restoreVocab(vocabID: id, now: now)
            }
        }
    }

    public func batchAddTag(vocabIDs: [String], tag: String, now: Date = Date()) throws {
        let cleaned = tag.trimmed
        guard !vocabIDs.isEmpty, !cleaned.isEmpty else { return }
        try connection.transaction {
            for id in vocabIDs {
                if let item = try fetchVocabItem(id: id) {
                    var tags = item.tags
                    if !tags.contains(where: { $0.caseInsensitiveCompare(cleaned) == .orderedSame }) {
                        tags.append(cleaned)
                        try updateTags(vocabID: id, tags: tags, now: now)
                    }
                }
            }
        }
    }

    public func fetchVocabCardMeta() throws -> [String: VocabCardMeta] {
        let rows = try connection.query("""
            SELECT c.vocab_id, c.state, c.stability, c.due_at, c.reps, c.lapses
            FROM fsrs_cards c
            JOIN vocab_items v ON v.id = c.vocab_id
            WHERE v.deleted_at IS NULL
            """)
        var map: [String: VocabCardMeta] = [:]
        for row in rows {
            guard let vocabID = row.string("vocab_id") else { continue }
            let state = CardState(rawValue: row.int("state") ?? 0) ?? .new
            let stability = row.double("stability") ?? 0
            let dueAt = Self.date(row["due_at"])
            let reps = row.int("reps") ?? 0
            let lapses = row.int("lapses") ?? 0
            map[vocabID] = VocabCardMeta(vocabID: vocabID, state: state, stability: stability, dueAt: dueAt, reps: reps, lapses: lapses)
        }
        return map
    }

    public func fetchReviewLogs(for vocabID: String, limit: Int = 50) throws -> [ReviewLogEntry] {
        let rows = try connection.query("""
            SELECT id, vocab_id, rating, mode, scheduled_days_after, stability_after, reviewed_at
            FROM review_logs
            WHERE vocab_id = ?
            ORDER BY reviewed_at DESC
            LIMIT ?
            """, bind: [.text(vocabID), .integer(Int64(limit))])
        return rows.compactMap { row -> ReviewLogEntry? in
            guard let id = row.string("id"), let vID = row.string("vocab_id") else { return nil }
            let rating = ReviewRating(rawValue: row.int("rating") ?? 3) ?? .good
            let mode = ReviewMode(rawValue: row.string("mode") ?? "flashcard") ?? .flashcard
            let days = row.int("scheduled_days_after") ?? 0
            let stab = row.double("stability_after") ?? 0
            let date = Self.date(row["reviewed_at"]) ?? Date()
            return ReviewLogEntry(id: id, vocabID: vID, rating: rating, mode: mode,
                                  scheduledDaysAfter: days, stabilityAfter: stab, reviewedAt: date)
        }
    }

    public func fetchAllTags() throws -> [TagCount] {
        let rows = try connection.query("SELECT tags FROM vocab_items WHERE deleted_at IS NULL AND is_archived = 0")
        var counts: [String: Int] = [:]
        for row in rows {
            let tags = Self.decodeTags(row.string("tags"))
            for tag in tags {
                let t = tag.trimmed
                guard !t.isEmpty else { continue }
                counts[t, default: 0] += 1
            }
        }
        return counts
            .map { TagCount(tag: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.tag.localizedCompare($1.tag) == .orderedAscending }
    }

    /// 单次 SQL 聚合查询返回 6 个筛选器计数（避免 6 次独立往返）。
    public func fetchFilterCounts(now: Date = Date(), dayBoundaryHour: Int = 4) throws -> [VocabFilter: Int] {
        let todayStart = Self.unix(ReviewMath.logicalDayStart(for: now, boundaryHour: dayBoundaryHour))
        let nowUnix = Self.unix(now)
        let row = try connection.query("""
            SELECT
                COUNT(*) AS all_c,
                SUM(CASE WHEN v.is_archived = 0 THEN 1 ELSE 0 END) AS active_c,
                SUM(CASE WHEN v.is_archived = 1 THEN 1 ELSE 0 END) AS archived_c,
                SUM(CASE WHEN v.is_archived = 0 AND v.created_at >= ? THEN 1 ELSE 0 END) AS today_c,
                SUM(CASE WHEN v.is_archived = 0 AND c.state != 0 AND c.due_at IS NOT NULL AND c.due_at <= ? THEN 1 ELSE 0 END) AS due_c,
                SUM(CASE WHEN v.is_archived = 0 AND c.state = 2 AND c.scheduled_days >= 21 AND c.stability >= 10 THEN 1 ELSE 0 END) AS mastered_c
            FROM vocab_items v
            LEFT JOIN fsrs_cards c ON c.vocab_id = v.id
            WHERE v.deleted_at IS NULL
            """, bind: [.integer(todayStart), .integer(nowUnix)]).first
        return [
            .all: row?.int("all_c") ?? 0,
            .active: row?.int("active_c") ?? 0,
            .archived: row?.int("archived_c") ?? 0,
            .today: row?.int("today_c") ?? 0,
            .due: row?.int("due_c") ?? 0,
            .mastered: row?.int("mastered_c") ?? 0
        ]
    }

    /// 供 AI 强化测验抽取目标生词（优先按最近复习/薄弱错词/今日新词排序，确保单次 SQL 精准抽取）。
    public func fetchRecentLearnedVocab(scope: AIQuizWordScope,
                                        limit: Int = 10,
                                        now: Date = Date(),
                                        dayBoundaryHour: Int = 4) throws -> [VocabItem] {
        let clamped = max(1, min(limit, 50))
        let rows: [SQLiteRow]
        switch scope {
        case .recentLearned:
            // 优先最近复习过的词，再按最近更新/收藏补足
            rows = try connection.query("""
                SELECT v.*
                FROM vocab_items v
                LEFT JOIN (
                    SELECT vocab_id, MAX(reviewed_at) AS last_rev
                    FROM review_logs
                    GROUP BY vocab_id
                ) r ON r.vocab_id = v.id
                WHERE v.deleted_at IS NULL AND v.is_archived = 0
                ORDER BY COALESCE(r.last_rev, v.updated_at) DESC, v.lookup_count DESC
                LIMIT ?
                """, bind: [.integer(Int64(clamped))])

        case .weakWords:
            // 优先遗忘次数多、最近评过重来/困难、或高难度的词
            rows = try connection.query("""
                SELECT v.*
                FROM vocab_items v
                LEFT JOIN fsrs_cards c ON c.vocab_id = v.id
                LEFT JOIN (
                    SELECT vocab_id, COUNT(*) AS hard_count
                    FROM review_logs
                    WHERE rating IN (1, 2)
                    GROUP BY vocab_id
                ) h ON h.vocab_id = v.id
                WHERE v.deleted_at IS NULL AND v.is_archived = 0
                ORDER BY COALESCE(c.lapses, 0) DESC, COALESCE(h.hard_count, 0) DESC, COALESCE(c.difficulty, 0) DESC, v.lookup_count DESC
                LIMIT ?
                """, bind: [.integer(Int64(clamped))])

        case .todayAdded:
            let todayStart = Self.unix(ReviewMath.logicalDayStart(for: now, boundaryHour: dayBoundaryHour))
            rows = try connection.query("""
                SELECT v.*
                FROM vocab_items v
                WHERE v.deleted_at IS NULL AND v.is_archived = 0 AND (v.created_at >= ? OR v.updated_at >= ?)
                ORDER BY v.updated_at DESC, v.lookup_count DESC
                LIMIT ?
                """, bind: [.integer(todayStart), .integer(todayStart), .integer(Int64(clamped))])
        }
        return rows.compactMap(mapVocab)
    }

    public func fetchSingleDueCard(vocabID: String, now: Date = Date()) throws -> DueCard? {
        let rows = try connection.query("""
            SELECT v.id AS vid, v.word, v.lemma, v.phonetic, v.lookup_count, v.created_at AS v_created,
                   c.state, c.stability, c.difficulty, c.elapsed_days, c.scheduled_days, c.reps, c.lapses,
                   c.due_at, c.last_review_at
            FROM vocab_items v
            LEFT JOIN fsrs_cards c ON c.vocab_id = v.id
            WHERE v.id = ? AND v.deleted_at IS NULL
            LIMIT 1
            """, bind: [.text(vocabID)])
        guard let row = rows.first, let id = row.string("vid"), let word = row.string("word") else { return nil }
        let stateRaw = row.int("state") ?? 0
        let state = CardState(rawValue: stateRaw) ?? .new
        let stability = row.double("stability") ?? 0
        let difficulty = row.double("difficulty") ?? 0
        let elapsedDays = row.int("elapsed_days") ?? 0
        let scheduledDays = row.int("scheduled_days") ?? 0
        let reps = row.int("reps") ?? 0
        let lapses = row.int("lapses") ?? 0
        let dueAt = Self.date(row["due_at"]) ?? now
        let lastReviewAt = Self.date(row["last_review_at"])
        let lookupCount = row.int("lookup_count") ?? 0
        let snap = CardSnapshot(state: stateRaw, stability: stability, difficulty: difficulty,
                                elapsedDays: elapsedDays, scheduledDays: scheduledDays,
                                reps: reps, lapses: lapses, dueAt: dueAt, lastReviewAt: lastReviewAt)
        let ctxs = try contexts(for: id, limit: 10)
        return DueCard(
            vocabID: id,
            word: word,
            phonetic: row.string("phonetic"),
            definitionPreview: nil,
            contexts: ctxs,
            isNew: state == .new,
            dueAt: dueAt,
            effectiveDueAt: ReviewMath.effectiveDue(dueAt: dueAt, lookupCount: lookupCount),
            lookupCount: lookupCount,
            priorityBoost: ReviewMath.priorityBoost(lookupCount: lookupCount),
            stateLabel: state.label,
            snapshot: snap
        )
    }

    // MARK: Reviews

    public func fetchDueCards(now: Date = Date(), config: SchedulerConfig = SchedulerConfig()) throws -> [DueCard] {
        let todayStart = ReviewMath.logicalDayStart(for: now, boundaryHour: config.dayBoundaryHour)
        let todayNew = try connection.query(
            "SELECT COUNT(*) AS v FROM review_logs WHERE was_new = 1 AND reviewed_at >= ?",
            bind: [.integer(Self.unix(todayStart))]).first?.int("v") ?? 0
        let todayReview = try connection.query(
            "SELECT COUNT(*) AS v FROM review_logs WHERE was_new = 0 AND reviewed_at >= ?",
            bind: [.integer(Self.unix(todayStart))]).first?.int("v") ?? 0
        let remainingNew = max(0, config.dailyNewLimit - todayNew)
        let remainingReview = max(0, config.dailyReviewLimit - todayReview)

        let rows = try connection.query("""
            SELECT v.id AS vid, v.word, v.lemma, v.phonetic, v.lookup_count, v.created_at AS v_created,
                   c.state, c.stability, c.difficulty, c.elapsed_days, c.scheduled_days, c.reps, c.lapses,
                   c.due_at, c.last_review_at
            FROM fsrs_cards c JOIN vocab_items v ON v.id = c.vocab_id
            WHERE v.deleted_at IS NULL AND v.is_archived = 0
            """)

        var newCards: [DueCard] = []
        var reviewCards: [DueCard] = []

        for row in rows {
            guard let vocabID = row.string("vid"), let word = row.string("word") else { continue }
            let lookupCount = row.int("lookup_count") ?? 0
            let snapshot = mapCard(row, vocabID: vocabID)
            let state = CardState(rawValue: snapshot.state) ?? .new
            let effective = ReviewMath.effectiveDue(dueAt: snapshot.dueAt, lookupCount: lookupCount)
            let dueCard = DueCard(
                vocabID: vocabID, word: word, phonetic: row.string("phonetic"), definitionPreview: nil,
                contexts: [], isNew: state == .new, dueAt: snapshot.dueAt, effectiveDueAt: effective,
                lookupCount: lookupCount, priorityBoost: ReviewMath.priorityBoost(lookupCount: lookupCount),
                stateLabel: state == .new ? "新词" : (snapshot.dueAt > now ? "提前复习" : state.label),
                snapshot: snapshot
            )
            if state == .new {
                if newCards.count < remainingNew { newCards.append(dueCard) }
            } else {
                if effective <= now && reviewCards.count < remainingReview { reviewCards.append(dueCard) }
            }
        }

        let sortedReviews = PriorityRanker.sortReviews(reviewCards)
        let sortedNew = PriorityRanker.sortNew(newCards)
        let interleaved = PriorityRanker.interleave(reviews: sortedReviews, newCards: sortedNew, newCardRatio: config.newCardRatio)
        return try interleaved.map { card in
            var c = card
            c.contexts = try contexts(for: card.vocabID, limit: 3)
            return c
        }
    }

    public func applyReview(vocabID: String, rating: ReviewRating, mode: ReviewMode,
                            now: Date = Date(), config: SchedulerConfig = SchedulerConfig(),
                            scheduler: FSRSScheduler = FSRSScheduler()) throws -> ReviewOutcome {
        let cardRows = try connection.query("SELECT * FROM fsrs_cards WHERE vocab_id = ? LIMIT 1", bind: [.text(vocabID)])
        let before: CardSnapshot
        if let row = cardRows.first {
            before = mapCard(row, vocabID: vocabID)
        } else {
            before = CardSnapshot(state: CardState.new.rawValue, dueAt: now)
        }
        let after = scheduler.schedule(card: before, rating: rating, now: now, config: config)
        let logID = UUID().uuidString
        let wasNew = before.state == CardState.new.rawValue ? 1 : 0

        try connection.transaction {
            try connection.execute("""
                INSERT INTO fsrs_cards (vocab_id, state, stability, difficulty, elapsed_days, scheduled_days, reps, lapses, due_at, last_review_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(vocab_id) DO UPDATE SET
                    state = excluded.state, stability = excluded.stability, difficulty = excluded.difficulty,
                    elapsed_days = excluded.elapsed_days, scheduled_days = excluded.scheduled_days,
                    reps = excluded.reps, lapses = excluded.lapses, due_at = excluded.due_at,
                    last_review_at = excluded.last_review_at, updated_at = excluded.updated_at
                """, bind: [.text(vocabID), .integer(Int64(after.state)), .real(after.stability), .real(after.difficulty),
                           .integer(Int64(after.elapsedDays)), .integer(Int64(after.scheduledDays)), .integer(Int64(after.reps)),
                           .integer(Int64(after.lapses)), .integer(Self.unix(after.dueAt)), .integer(Self.unix(now)), .integer(Self.unix(now))])
            try connection.execute("""
                INSERT INTO review_logs (id, vocab_id, rating, mode, duration_ms, was_new, scheduled_days_after, stability_after, reviewed_at)
                VALUES (?, ?, ?, ?, NULL, ?, ?, ?, ?)
                """, bind: [.text(logID), .text(vocabID), .integer(Int64(rating.rawValue)), .text(mode.rawValue),
                           .integer(Int64(wasNew)), .integer(Int64(after.scheduledDays)), .real(after.stability), .integer(Self.unix(now))])
        }

        return ReviewOutcome(logID: logID, vocabID: vocabID, cardBefore: before, cardAfter: after,
                             nextIntervalDays: after.scheduledDays, nextDueAt: after.dueAt, rating: rating, mode: mode)
    }

    public func undoReview(_ outcome: ReviewOutcome, now: Date = Date()) throws {
        let before = outcome.cardBefore
        try connection.transaction {
            try connection.execute("DELETE FROM review_logs WHERE id = ?", bind: [.text(outcome.logID)])
            try connection.execute("""
                UPDATE fsrs_cards SET state = ?, stability = ?, difficulty = ?, elapsed_days = ?, scheduled_days = ?,
                    reps = ?, lapses = ?, due_at = ?, last_review_at = ?, updated_at = ?
                WHERE vocab_id = ?
                """, bind: [.integer(Int64(before.state)), .real(before.stability), .real(before.difficulty),
                           .integer(Int64(before.elapsedDays)), .integer(Int64(before.scheduledDays)),
                           .integer(Int64(before.reps)), .integer(Int64(before.lapses)), .integer(Self.unix(before.dueAt)),
                           before.lastReviewAt.map { .integer(Self.unix($0)) } ?? .null, .integer(Self.unix(now)), .text(outcome.vocabID)])
        }
    }

    // MARK: Saved sentences

    public func saveSentence(text: String, translation: String? = nil, sourceApp: String? = nil,
                             now: Date = Date()) throws -> SavedSentence? {
        let trimmed = text.trimmed
        guard !trimmed.isEmpty else { return nil }
        let hash = Self.sentenceHash(trimmed)
        if let existing = try connection.query("SELECT * FROM saved_sentences WHERE text_hash = ? AND deleted_at IS NULL LIMIT 1",
                                               bind: [.text(hash)]).first,
           let id = existing.string("id") {
            return SavedSentence(id: id, text: existing.string("text") ?? trimmed,
                                 translation: existing.string("translation"), sourceApp: existing.string("source_app"),
                                 createdAt: Self.date(existing["created_at"]) ?? now)
        }
        let id = UUID().uuidString
        try connection.execute("""
            INSERT INTO saved_sentences (id, text, text_hash, translation, source_app, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """, bind: [.text(id), .text(trimmed), .text(hash), translation.map { .text($0) } ?? .null,
                       sourceApp.map { .text($0) } ?? .null, .integer(Self.unix(now)), .integer(Self.unix(now))])
        return SavedSentence(id: id, text: trimmed, translation: translation, sourceApp: sourceApp, createdAt: now)
    }

    public func fetchSavedSentences(search: String = "", limit: Int = 200) throws -> [SavedSentence] {
        let trimmed = search.trimmed
        let rows: [SQLiteRow]
        if trimmed.isEmpty {
            rows = try connection.query("""
                SELECT id, text, translation, source_app, created_at
                FROM saved_sentences
                WHERE deleted_at IS NULL
                ORDER BY created_at DESC
                LIMIT ?
                """, bind: [.integer(Int64(limit))])
        } else {
            let pattern = "%\(escapeLike(trimmed))%"
            rows = try connection.query("""
                SELECT id, text, translation, source_app, created_at
                FROM saved_sentences
                WHERE deleted_at IS NULL AND (text LIKE ? ESCAPE '\\' OR COALESCE(translation, '') LIKE ? ESCAPE '\\')
                ORDER BY created_at DESC
                LIMIT ?
                """, bind: [.text(pattern), .text(pattern), .integer(Int64(limit))])
        }
        return rows.compactMap { row in
            guard let id = row.string("id"), let text = row.string("text") else { return nil }
            return SavedSentence(
                id: id,
                text: text,
                translation: row.string("translation"),
                sourceApp: row.string("source_app"),
                createdAt: Self.date(row["created_at"]) ?? Date()
            )
        }
    }

    public func deleteSavedSentence(id: String, now: Date = Date()) throws {
        try connection.execute("UPDATE saved_sentences SET deleted_at = ?, updated_at = ? WHERE id = ?",
                               bind: [.integer(Self.unix(now)), .integer(Self.unix(now)), .text(id)])
    }

    public func restoreSavedSentence(id: String, now: Date = Date()) throws {
        try connection.execute("UPDATE saved_sentences SET deleted_at = NULL, updated_at = ? WHERE id = ?",
                               bind: [.integer(Self.unix(now)), .text(id)])
    }

    public func fetchExtendedStats(days: Int? = nil, now: Date = Date(), dayBoundaryHour: Int = 4) throws -> ExtendedStats {
        var result = ExtendedStats()
        let sinceClause: String
        var binds: [SQLValue] = []
        if let days, days > 0 {
            let todayStart = ReviewMath.logicalDayStart(for: now, boundaryHour: dayBoundaryHour)
            let rangeStart = Calendar.current.date(byAdding: .day, value: -(days - 1), to: todayStart) ?? todayStart
            sinceClause = "WHERE reviewed_at >= ?"
            binds = [.integer(Self.unix(rangeStart))]
        } else {
            sinceClause = ""
        }
        let ratingRows = try connection.query("SELECT rating, COUNT(*) AS c FROM review_logs \(sinceClause) GROUP BY rating", bind: binds)
        for row in ratingRows {
            let r = row.int("rating") ?? 0
            let c = row.int("c") ?? 0
            switch r {
            case 1: result.ratingBreakdown.again = c
            case 2: result.ratingBreakdown.hard = c
            case 3: result.ratingBreakdown.good = c
            case 4: result.ratingBreakdown.easy = c
            default: break
            }
        }

        let stateRows = try connection.query("""
            SELECT c.state, c.stability
            FROM fsrs_cards c
            JOIN vocab_items v ON v.id = c.vocab_id
            WHERE v.deleted_at IS NULL AND v.is_archived = 0
            """)
        for row in stateRows {
            let s = row.int("state") ?? 0
            let stab = row.double("stability") ?? 0
            switch s {
            case 0: result.cardStates.newCount += 1
            case 1, 3: result.cardStates.learningCount += 1
            case 2:
                if stab >= 21.0 { result.cardStates.masteredCount += 1 }
                else { result.cardStates.reviewCount += 1 }
            default: break
            }
        }

        let appRows = try connection.query("""
            SELECT COALESCE(NULLIF(TRIM(source_app), ''), 'LexiFlow') AS app_name, COUNT(*) AS c
            FROM vocab_contexts c
            JOIN vocab_items v ON v.id = c.vocab_id
            WHERE c.deleted_at IS NULL AND v.deleted_at IS NULL
            GROUP BY app_name
            ORDER BY c DESC
            LIMIT 5
            """)
        result.topSourceApps = appRows.compactMap { row in
            guard let name = row.string("app_name") else { return nil }
            return SourceAppStat(appName: name, count: row.int("c") ?? 0)
        }

        let hardRows = try connection.query("""
            SELECT v.id, v.word, COUNT(r.id) AS again_c, MAX(r.reviewed_at) AS last_at
            FROM review_logs r
            JOIN vocab_items v ON v.id = r.vocab_id
            WHERE r.rating = 1 AND v.deleted_at IS NULL
            GROUP BY v.id, v.word
            ORDER BY again_c DESC, last_at DESC
            LIMIT 10
            """)
        result.hardestWords = hardRows.compactMap { row in
            guard let id = row.string("id"), let word = row.string("word") else { return nil }
            return HardWordStat(vocabID: id, word: word, againCount: row.int("again_c") ?? 0, lastReviewAt: Self.date(row["last_at"]))
        }

        return result
    }


    // MARK: Stats

    // MARK: Translation history (local translation_cache)

    private static func translationKey(engine: String, sourceLang: String, targetLang: String, sourceText: String) -> String {
        let normalized = sourceText.precomposedStringWithCanonicalMapping
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let digest = SHA256.hash(data: Data("\(engine)|\(sourceLang)|\(targetLang)|\(normalized)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public func saveTranslation(sourceLang: String, targetLang: String, engine: String,
                                sourceText: String, resultText: String, now: Date = Date()) throws {
        let src = sourceText.trimmed
        let dst = resultText.trimmed
        guard !src.isEmpty, !dst.isEmpty else { return }
        let key = Self.translationKey(engine: engine, sourceLang: sourceLang, targetLang: targetLang, sourceText: src)
        try connection.execute("""
            INSERT INTO translation_cache (cache_key, source_lang, target_lang, engine, source_text, result_text, created_at, last_used_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(cache_key) DO UPDATE SET
                result_text = excluded.result_text, last_used_at = excluded.last_used_at
            """, bind: [.text(key), .text(sourceLang), .text(targetLang), .text(engine),
                       .text(String(src.prefix(10000))), .text(String(dst.prefix(10000))),
                       .integer(Self.unix(now)), .integer(Self.unix(now))])
        try connection.execute("""
            DELETE FROM translation_cache WHERE cache_key NOT IN (
                SELECT cache_key FROM translation_cache ORDER BY last_used_at DESC LIMIT 200
            )
            """)
    }

    public func saveExternalExamples(_ seeds: [ExternalExampleSeed], packName: String, now: Date = Date()) throws -> Int {
        guard !seeds.isEmpty else { return 0 }
        let before = try connection.scalarInt("SELECT COUNT(*) AS v FROM user_examples")
        try connection.transaction {
            for seed in seeds {
                let id = UUID().uuidString
                try connection.run("""
                    INSERT OR IGNORE INTO user_examples (id, word, normalized_word, sentence, translation, source, license, created_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """, bind: [
                        .text(id), .text(seed.word), .text(seed.normalizedWord), .text(seed.sentence),
                        seed.translation.map { .text($0) } ?? .null, .text(packName),
                        .text("用户导入（请确认来源许可）"), .integer(Int64(now.timeIntervalSince1970))
                    ])
            }
        }
        let after = try connection.scalarInt("SELECT COUNT(*) AS v FROM user_examples")
        return Int(after - before)
    }

    public func userExamples(for normalizedWord: String, limit: Int = 8) throws -> [WordExample] {
        let rows = try connection.query(
            "SELECT sentence, translation, source FROM user_examples WHERE normalized_word = ? ORDER BY created_at DESC LIMIT ?",
            bind: [.text(normalizedWord), .integer(Int64(limit))]
        )
        return rows.compactMap { row in
            guard let en = row.string("sentence") else { return nil }
            return WordExample(en: en, zh: row.string("translation") ?? "", source: row.string("source") ?? "用户导入", category: "外部导入")
        }
    }

    public func clearExternalExamples() throws -> Int {
        let before = try connection.scalarInt("SELECT COUNT(*) AS v FROM user_examples")
        try connection.run("DELETE FROM user_examples")
        return Int(before)
    }

    // MARK: AI cache

    public func aiCachedResult(cacheKey: String) throws -> String? {
        try connection.query(
            "SELECT result_markdown FROM ai_cache WHERE cache_key = ? LIMIT 1",
            bind: [.text(cacheKey)]
        ).first?.string("result_markdown")
    }

    @discardableResult
    public func saveAIResult(cacheKey: String, taskType: String, model: String,
                             sourceHash: String, resultMarkdown: String,
                             now: Date = Date()) throws -> Bool {
        try connection.run("""
            INSERT OR REPLACE INTO ai_cache (id, cache_key, task_type, model, source_hash, result_markdown, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """, bind: [
                .text(UUID().uuidString), .text(cacheKey), .text(taskType), .text(model),
                .text(sourceHash), .text(resultMarkdown), .integer(Int64(now.timeIntervalSince1970))
            ])
        return true
    }

    public func clearAICache() throws -> Int {
        let before = try connection.scalarInt("SELECT COUNT(*) AS v FROM ai_cache")
        try connection.run("DELETE FROM ai_cache")
        return Int(before)
    }

    public func recentLookupQueries(limit: Int = 8) throws -> [String] {
        try connection.query(
            "SELECT query FROM lookup_logs WHERE length(query) <= 40 GROUP BY lower(query) ORDER BY MAX(created_at) DESC LIMIT ?",
            bind: [.integer(Int64(limit))]
        ).compactMap { $0.string("query") }
    }

    public func recentTranslations(limit: Int = 30) throws -> [TranslationHistoryItem] {
        try connection.query("SELECT * FROM translation_cache ORDER BY last_used_at DESC LIMIT ?",
                             bind: [.integer(Int64(limit))]).compactMap { row in
            guard let key = row.string("cache_key"), let engine = row.string("engine"),
                  let source = row.string("source_text"), let result = row.string("result_text") else { return nil }
            return TranslationHistoryItem(
                id: key,
                sourceLang: row.string("source_lang") ?? "",
                targetLang: row.string("target_lang") ?? "",
                engine: engine,
                sourceText: source,
                resultText: result,
                createdAt: Self.date(row["created_at"]) ?? Date(),
                lastUsedAt: Self.date(row["last_used_at"]) ?? Date()
            )
        }
    }


    public func clearTranslationHistory() throws {
        try connection.execute("DELETE FROM translation_cache")
    }

    public func stats(now: Date = Date(), config: SchedulerConfig = SchedulerConfig(), scheduler: FSRSScheduler = FSRSScheduler()) throws -> VocabStats {
        var s = VocabStats()
        s.totalVocab = try connection.query("SELECT COUNT(*) AS v FROM vocab_items WHERE deleted_at IS NULL AND is_archived = 0").first?.int("v") ?? 0
        s.archived = try connection.query("SELECT COUNT(*) AS v FROM vocab_items WHERE deleted_at IS NULL AND is_archived = 1").first?.int("v") ?? 0
        s.contextsCount = try connection.query("""
            SELECT COUNT(*) AS v FROM vocab_contexts c JOIN vocab_items v ON v.id = c.vocab_id
            WHERE c.deleted_at IS NULL AND v.deleted_at IS NULL
            """).first?.int("v") ?? 0
        let todayStart = ReviewMath.logicalDayStart(for: now, boundaryHour: config.dayBoundaryHour)
        s.todayReviews = try connection.query("SELECT COUNT(*) AS v FROM review_logs WHERE reviewed_at >= ?",
                                              bind: [.integer(Self.unix(todayStart))]).first?.int("v") ?? 0
        let total = try connection.query("SELECT COUNT(*) AS v, SUM(CASE WHEN rating >= 3 THEN 1 ELSE 0 END) AS ok FROM review_logs").first
        s.totalReviews = total?.int("v") ?? 0
        let ok = total?.int("ok") ?? 0
        s.retentionEstimate = s.totalReviews > 0 ? Double(ok) / Double(s.totalReviews) : 0

        let queue = try fetchDueCards(now: now, config: config)
        s.dueReview = queue.filter { !$0.isNew }.count
        s.newAvailable = queue.filter { $0.isNew }.count

        // 连续天数：从今天（若今天无记录则昨天）向前数连续有复习记录的逻辑日
        let logRows = try connection.query("SELECT reviewed_at FROM review_logs ORDER BY reviewed_at DESC LIMIT 3000")
        var days = Set<Date>()
        for row in logRows {
            guard let date = Self.date(row["reviewed_at"]) else { continue }
            days.insert(ReviewMath.logicalDayStart(for: date, boundaryHour: config.dayBoundaryHour))
        }
        var cursor = todayStart
        if !days.contains(cursor) {
            cursor = Calendar.current.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        var streak = 0
        while days.contains(cursor) {
            streak += 1
            guard let prev = Calendar.current.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        s.streakDays = streak
        return s
    }

    public func dailyReviewPoints(days: Int = 14, now: Date = Date(), dayBoundaryHour: Int = 4) throws -> [DailyReviewPoint] {
        let calendar = Calendar.current
        let todayStart = ReviewMath.logicalDayStart(for: now, boundaryHour: dayBoundaryHour)
        let dayCount = max(1, days)
        guard let rangeStart = calendar.date(byAdding: .day, value: -(dayCount - 1), to: todayStart) else { return [] }
        let rows = try connection.query("SELECT rating, reviewed_at FROM review_logs WHERE reviewed_at >= ? ORDER BY reviewed_at ASC",
                                        bind: [.integer(Self.unix(rangeStart))])
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"

        var buckets: [Date: (Int, Int)] = [:]
        for row in rows {
            guard let date = Self.date(row["reviewed_at"]) else { continue }
            let day = ReviewMath.logicalDayStart(for: date, boundaryHour: dayBoundaryHour)
            let rating = row.int("rating") ?? 3
            var pair = buckets[day] ?? (0, 0)
            pair.0 += 1
            if rating == 1 { pair.1 += 1 }
            buckets[day] = pair
        }
        var points: [DailyReviewPoint] = []
        for i in 0..<dayCount {
            guard let day = calendar.date(byAdding: .day, value: i, to: rangeStart) else { continue }
            let pair = buckets[day] ?? (0, 0)
            points.append(DailyReviewPoint(dayKey: formatter.string(from: day), date: day, count: pair.0, againCount: pair.1))
        }
        return points
    }

    // MARK: Export / Import / Backup

    public func exportCSV(to url: URL, now: Date = Date()) throws -> Int {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let rows = try connection.query("""
            SELECT v.word, v.lemma, v.phonetic, v.tags, v.custom_note, v.lookup_count, v.created_at, v.is_archived,
                   c.sentence, c.sentence_translation, c.source_app, c.created_at AS ctx_created
            FROM vocab_items v
            LEFT JOIN vocab_contexts c ON c.vocab_id = v.id AND c.deleted_at IS NULL
            WHERE v.deleted_at IS NULL
            ORDER BY v.created_at DESC, c.created_at ASC
            """)
        var csvRows: [[String]] = []
        for row in rows {
            guard let word = row.string("word"), let lemma = row.string("lemma") else { continue }
            let createdAt = Self.date(row["created_at"]).map { iso.string(from: $0) } ?? ""
            let contextCreated = Self.date(row["ctx_created"]).map { iso.string(from: $0) } ?? ""
            csvRows.append([
                word, lemma, row.string("phonetic") ?? "",
                Self.decodeTags(row.string("tags")).joined(separator: ","),
                row.string("custom_note") ?? "", String(row.int("lookup_count") ?? 0),
                createdAt, (row.int("is_archived") ?? 0) == 1 ? "true" : "false",
                row.string("sentence") ?? "", row.string("sentence_translation") ?? "",
                row.string("source_app") ?? "", contextCreated
            ])
        }
        let content = CSVCodec.serialize(rows: csvRows)
        try content.write(to: url, atomically: true, encoding: .utf8)
        return csvRows.count
    }

    public func importCSV(from url: URL, now: Date = Date()) throws -> CSVImportSummary {
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else {
            throw LexiError.storageWriteFailed("CSV 不是有效的 UTF-8 文件")
        }
        let records = CSVCodec.dictionaryRows(from: text)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        var summary = CSVImportSummary()

        for record in records {
            let word = (record["word"] ?? "").trimmed
            let lemma = (record["lemma"] ?? "").trimmed
            let display = word.isEmpty ? lemma : word
            let lemmaValue = lemma.isEmpty ? word : lemma
            guard !display.isEmpty, !lemmaValue.isEmpty else {
                summary.skipped += 1
                continue
            }
            let normalized = lemmaValue.normalizedWordKey
            let existing = try connection.query("SELECT id, lookup_count FROM vocab_items WHERE normalized_lemma = ? AND deleted_at IS NULL LIMIT 1",
                                                bind: [.text(normalized)]).first
            let importedCount = Int(record["lookup_count"] ?? "") ?? 1
            let phonetic = (record["phonetic"] ?? "").trimmed
            let note = record["custom_note"] ?? ""
            let tags = (record["tags"] ?? "").split(separator: ",").map { String($0).trimmed }.filter { !$0.isEmpty }
            let created = iso.date(from: record["created_at"] ?? "") ?? now
            let archived = (record["archived"] ?? "").lowercased() == "true"

            let vocabID: String
            if let existing {
                vocabID = existing.string("id") ?? UUID().uuidString
                let oldCount = existing.int("lookup_count") ?? 0
                let oldTags = try connection.query("SELECT tags FROM vocab_items WHERE id = ? LIMIT 1", bind: [.text(vocabID)]).first?.string("tags")
                let mergedTags = Array(Set(Self.decodeTags(oldTags) + tags)).sorted()
                try connection.execute("""
                    UPDATE vocab_items SET lookup_count = ?, tags = ?, custom_note = CASE WHEN custom_note = '' THEN ? ELSE custom_note END,
                        phonetic = COALESCE(phonetic, ?), updated_at = ? WHERE id = ?
                    """, bind: [.integer(Int64(max(oldCount, importedCount))), .text(Self.encodeTags(mergedTags)),
                               .text(note), phonetic.isEmpty ? .null : .text(phonetic), .integer(Self.unix(now)), .text(vocabID)])
                summary.merged += 1
            } else {
                vocabID = UUID().uuidString
                let count = max(1, importedCount)
                try connection.execute("""
                    INSERT INTO vocab_items
                    (id, word, lemma, normalized_lemma, phonetic, custom_note, tags, lookup_count, priority_boost,
                     created_at, updated_at, is_archived, archived_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, bind: [.text(vocabID), .text(display), .text(lemmaValue), .text(normalized),
                               phonetic.isEmpty ? .null : .text(phonetic), .text(note), .text(Self.encodeTags(tags)),
                               .integer(Int64(count)), .real(ReviewMath.priorityBoost(lookupCount: count)),
                               .integer(Self.unix(created)), .integer(Self.unix(now)),
                               .integer(archived ? 1 : 0), archived ? .integer(Self.unix(now)) : .null])
                try connection.execute("""
                    INSERT OR IGNORE INTO fsrs_cards (vocab_id, state, stability, difficulty, elapsed_days, scheduled_days, reps, lapses, due_at, updated_at)
                    VALUES (?, 0, 0, 0, 0, 0, 0, 0, ?, ?)
                    """, bind: [.text(vocabID), .integer(Self.unix(now)), .integer(Self.unix(now))])
                summary.added += 1
            }

            let sentence = (record["context_sentence"] ?? "").trimmed
            if !sentence.isEmpty {
                let hash = Self.sentenceHash(sentence)
                let dup = try connection.query("SELECT id FROM vocab_contexts WHERE vocab_id = ? AND sentence_hash = ? AND deleted_at IS NULL LIMIT 1",
                                               bind: [.text(vocabID), .text(hash)])
                if dup.isEmpty {
                    let ctxCreated = iso.date(from: record["context_created_at"] ?? "") ?? now
                    try connection.execute("""
                        INSERT INTO vocab_contexts
                        (id, vocab_id, sentence, sentence_hash, sentence_translation, source_app, created_at, updated_at)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                        """, bind: [.text(UUID().uuidString), .text(vocabID), .text(sentence), .text(hash),
                                   record["context_translation"].map { .text($0) } ?? .null,
                                   record["context_source_app"].map { .text($0) } ?? .null,
                                   .integer(Self.unix(ctxCreated)), .integer(Self.unix(now))])
                    summary.contextsAdded += 1
                }
            }
        }
        return summary
    }

    /// 使用 VACUUM INTO 生成一致性备份快照。
    public func backup(to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
        let escaped = url.path.replacingOccurrences(of: "'", with: "''")
        try connection.execute("VACUUM INTO '\(escaped)'")
    }

    /// 校验并原子恢复本地 SQLite 备份：
    /// 1) 校验备份文件的 SQLite 完整性、schema 版本与核心表；
    /// 2) 自动在 `AutoBackups/` 保存当前数据快照（最多保留最近 3 份）；
    /// 3) 关闭当前连接并原子替换磁盘文件，随后重新打开并按需迁移；若失败则自动回滚。
    public func restoreBackup(from url: URL) throws -> RestoreBackupResult {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            throw LexiError.storageCorrupted("备份文件不存在：\(url.lastPathComponent)")
        }

        // 1. 验证备份文件合法性
        do {
            let candidate = try SQLiteConnection(path: url.path, readonly: true)
            let checkRows = try candidate.query("PRAGMA quick_check")
            let checkResult = checkRows.first?.string("quick_check") ?? ""
            guard checkResult.lowercased() == "ok" else {
                throw LexiError.storageCorrupted("备份文件完整性校验失败（\(checkResult)）")
            }
            let versionRows = try candidate.query("PRAGMA user_version")
            let version = versionRows.first?.int("user_version") ?? 0
            if version > Self.schemaVersion {
                throw LexiError.migrationFailed(from: version, to: Self.schemaVersion)
            }
            let tableRows = try candidate.query(
                "SELECT name FROM sqlite_master WHERE type='table' AND name='vocab_items' LIMIT 1"
            )
            guard !tableRows.isEmpty else {
                throw LexiError.storageCorrupted("所选文件不是有效的 LexiFlow 备份数据库")
            }
        } catch let error as LexiError {
            throw error
        } catch {
            throw LexiError.storageCorrupted("无法读取备份文件：\(error.localizedDescription)")
        }

        // 2. 自动保存当前数据库快照（保留最近 3 份）
        let dbURL = URL(fileURLWithPath: path)
        let autoDir = dbURL.deletingLastPathComponent().appendingPathComponent("AutoBackups", isDirectory: true)
        try fm.createDirectory(at: autoDir, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let autoBackupURL = autoDir.appendingPathComponent("pre-restore-\(formatter.string(from: Date())).sqlite")
        try backup(to: autoBackupURL)
        pruneAutoBackups(in: autoDir, keepLatest: 3)

        // 3. 释放当前文件连接，替换主库文件并重新打开
        _ = try? connection.execute("PRAGMA wal_checkpoint(TRUNCATE)")
        connection = try SQLiteConnection(path: ":memory:")

        for suffix in ["-wal", "-shm"] {
            let sidecar = path + suffix
            if fm.fileExists(atPath: sidecar) {
                try? fm.removeItem(atPath: sidecar)
            }
        }

        do {
            if fm.fileExists(atPath: path) {
                try fm.removeItem(atPath: path)
            }
            try fm.copyItem(at: url, to: dbURL)

            let reopened = try SQLiteConnection(path: path)
            try reopened.execute("PRAGMA journal_mode=WAL")
            try reopened.execute("PRAGMA synchronous=NORMAL")
            try reopened.execute("PRAGMA foreign_keys=ON")
            try reopened.execute("PRAGMA busy_timeout=3000")
            try reopened.execute("PRAGMA cache_size=-8000")
            try Self.migrate(reopened)
            try Self.checkIntegrity(reopened)
            connection = reopened

            let count = try connection.scalarInt("SELECT COUNT(*) AS v FROM vocab_items WHERE deleted_at IS NULL")
            return RestoreBackupResult(vocabCount: count, autoBackupURL: autoBackupURL)
        } catch {
            // 回滚到恢复前自动快照
            if fm.fileExists(atPath: path) { try? fm.removeItem(atPath: path) }
            try? fm.copyItem(at: autoBackupURL, to: dbURL)
            if let rollbackConn = try? SQLiteConnection(path: path) {
                _ = try? rollbackConn.execute("PRAGMA journal_mode=WAL")
                _ = try? rollbackConn.execute("PRAGMA foreign_keys=ON")
                connection = rollbackConn
            }
            throw LexiError.storageWriteFailed("恢复备份失败，已自动回滚到恢复前状态：\(error.localizedDescription)")
        }
    }

    private func pruneAutoBackups(in directory: URL, keepLatest: Int) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let sorted = files
            .filter { $0.pathExtension == "sqlite" }
            .sorted { lhs, rhs in
                let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return lDate > rDate
            }
        for stale in sorted.dropFirst(max(1, keepLatest)) {
            try? fm.removeItem(at: stale)
        }
    }




    private func escapeLike(_ input: String) -> String {
        input.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }
}
