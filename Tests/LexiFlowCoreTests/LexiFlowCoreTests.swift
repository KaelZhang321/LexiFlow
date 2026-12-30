import XCTest
@testable import LexiFlowCore

final class LexiFlowCoreTests: XCTestCase {
    // MARK: Helpers

    private func makeTempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("lexiflow-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: Text cleaner

    func testPDFLineBreakAndHyphenCleaning() {
        let raw = "This is a long sen-\ntence that was broken across\nlines.\n\nSecond paragraph."
        let cleaned = TextCleaner.clean(raw, hint: .pdf)
        XCTAssertTrue(cleaned.wasCleaned)
        XCTAssertTrue(cleaned.text.contains("sentence that was broken across lines."))
        XCTAssertGreaterThanOrEqual(cleaned.mergedLineBreaks, 1)
        XCTAssertEqual(cleaned.hyphenRepairs, 1)
        XCTAssertTrue(cleaned.text.contains("\n\nSecond paragraph."))
        XCTAssertEqual(cleaned.original, raw)
    }

    func testCleanerPreservesCodeAndURLs() {
        let raw = "    let a = 1\n    let b = 2"
        let cleaned = TextCleaner.clean(raw, hint: .plain)
        XCTAssertEqual(cleaned.mergedLineBreaks, 0)
        XCTAssertTrue(cleaned.text.contains("let a = 1"))
        XCTAssertTrue(cleaned.text.contains("let b = 2"))
    }

    func testCleanerNormalizesZeroWidthAndWhitespace() {
        let raw = "hello\u{200B}   world\r\nnext"
        let cleaned = TextCleaner.clean(raw, hint: .plain)
        XCTAssertFalse(cleaned.text.contains("\u{200B}"))
        XCTAssertFalse(cleaned.text.contains("   "))
        XCTAssertFalse(cleaned.text.contains("\r"))
    }

    func testCleanerNoOpForSingleLine() {
        let cleaned = TextCleaner.clean("Hello world.", hint: .auto)
        XCTAssertEqual(cleaned.text, "Hello world.")
        XCTAssertFalse(cleaned.wasCleaned)
    }

    // MARK: Dictionary formatter

    func testParseChineseGroupsByPOSAndSemicolon() {
        let groups = DictionaryDefinitionFormatter.parseChinese("n. 苹果；家伙\nv. 工作；运转")
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].senses.count, 2)
        XCTAssertEqual(groups[1].senses.count, 2)
        XCTAssertTrue(groups[0].pos?.contains("n") ?? false)
        XCTAssertTrue(groups[1].pos?.contains("v") ?? false)
    }

    func testParseSystemDefinitionSplitsInlineText() {
        let groups = DictionaryDefinitionFormatter.parseSystemDefinition("apple |ˈapəl| noun 1. the round fruit of a tree. 2. the tree bearing this fruit.")
        XCTAssertFalse(groups.isEmpty)
        XCTAssertGreaterThanOrEqual(groups.flatMap(\.senses).count, 1)
        XCTAssertFalse(groups.flatMap(\.senses).contains { $0.contains("apple |") })
    }

    func testDefinitionPreviewTruncates() {
        let groups = [DefinitionGroup(pos: "n.", senses: [String(repeating: "x", count: 120)])]
        let preview = DictionaryDefinitionFormatter.preview(groups, limit: 40)
        XCTAssertLessThanOrEqual(preview.count, 44)
    }

    // MARK: Cloze

    func testClozeReplacesAllOccurrences() {
        let result = ClozeBuilder.build(sentence: "I was running late, so I kept running.", word: "running", lemma: "run")
        XCTAssertTrue(result.didReplace)
        XCTAssertGreaterThanOrEqual(result.blankCount, 2)
        XCTAssertTrue(result.blankedSentence.contains("____"))
        XCTAssertFalse(result.blankedSentence.lowercased().contains("running"))
    }

    func testClozeNoMatchReportsNotReplaced() {
        let result = ClozeBuilder.build(sentence: "Nothing here matches.", word: "apple")
        XCTAssertFalse(result.didReplace)
        XCTAssertEqual(result.blankCount, 0)
    }

    // MARK: FSRS

    func testNewCardGoodSchedulesReview() {
        let scheduler = FSRSScheduler()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let card = scheduler.schedule(card: nil, rating: .good, now: now, config: SchedulerConfig())
        XCTAssertEqual(card.state, CardState.review.rawValue)
        XCTAssertGreaterThanOrEqual(card.scheduledDays, 1)
        XCTAssertGreaterThan(card.dueAt, now)
        XCTAssertEqual(card.reps, 1)
        XCTAssertGreaterThan(card.stability, 0)
        XCTAssertGreaterThanOrEqual(card.difficulty, 1)
        XCTAssertLessThanOrEqual(card.difficulty, 10)
    }

    func testNewCardAgainEntersLearningForTenMinutes() {
        let scheduler = FSRSScheduler()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let card = scheduler.schedule(card: nil, rating: .again, now: now, config: SchedulerConfig())
        XCTAssertEqual(card.state, CardState.learning.rawValue)
        XCTAssertEqual(card.scheduledDays, 0)
        XCTAssertEqual(card.dueAt.timeIntervalSince(now), 600, accuracy: 0.5)
    }

    func testReviewAgainIncrementsLapsesAndRelearning() {
        let scheduler = FSRSScheduler()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let first = scheduler.schedule(card: nil, rating: .good, now: now, config: SchedulerConfig())
        let lapsed = scheduler.schedule(card: first, rating: .again, now: now.addingTimeInterval(86400 * 2), config: SchedulerConfig())
        XCTAssertEqual(lapsed.state, CardState.relearning.rawValue)
        XCTAssertEqual(lapsed.lapses, 1)
        XCTAssertEqual(lapsed.dueAt.timeIntervalSince(now.addingTimeInterval(86400 * 2)), 600, accuracy: 0.5)
    }

    func testIntervalShrinksWithHigherRetentionAndRespectsMaximum() {
        let scheduler = FSRSScheduler()
        let low = scheduler.intervalDays(stability: 10, desiredRetention: 0.90)
        let high = scheduler.intervalDays(stability: 10, desiredRetention: 0.95)
        XCTAssertLessThan(high, low)
        let huge = scheduler.schedule(
            card: CardSnapshot(state: CardState.review.rawValue, stability: 100000, difficulty: 5, dueAt: Date()),
            rating: .easy,
            now: Date(),
            config: SchedulerConfig(maximumIntervalDays: 365)
        )
        XCTAssertLessThanOrEqual(huge.scheduledDays, 365)
        XCTAssertGreaterThanOrEqual(scheduler.intervalDays(stability: 0.01, desiredRetention: 0.90), 1)
    }

    func testPreviewLabelsHasAllRatings() {
        let scheduler = FSRSScheduler()
        let labels = scheduler.previewLabels(card: nil, now: Date(), config: SchedulerConfig())
        XCTAssertEqual(labels.count, 4)
        for rating in ReviewRating.allCases {
            XCTAssertNotNil(labels[rating])
        }
    }

    func testRetrievabilityDecreasesOverTime() {
        let scheduler = FSRSScheduler()
        let r1 = scheduler.retrievability(stability: 5, elapsedDays: 1)
        let r2 = scheduler.retrievability(stability: 5, elapsedDays: 10)
        XCTAssertGreaterThan(r1, r2)
        XCTAssertGreaterThan(r1, 0.9)
        XCTAssertLessThan(r2, 0.9)
    }

    // MARK: Priority

    func testPriorityBoostAndEffectiveDue() {
        XCTAssertEqual(ReviewMath.priorityBoost(lookupCount: 0), 0, accuracy: 0.0001)
        let boost = ReviewMath.priorityBoost(lookupCount: 10)
        XCTAssertGreaterThan(boost, 0)
        XCTAssertLessThanOrEqual(boost, 2.0)
        let due = Date(timeIntervalSince1970: 1_700_000_000)
        let effective = ReviewMath.effectiveDue(dueAt: due, lookupCount: 20)
        XCTAssertEqual(due.timeIntervalSince(effective), 7 * 86400, accuracy: 0.5)
        let effectiveSmall = ReviewMath.effectiveDue(dueAt: due, lookupCount: 2)
        XCTAssertEqual(due.timeIntervalSince(effectiveSmall), 1 * 86400, accuracy: 0.5)
    }

    func testInterleaveReviewNewRatio() {
        func card(_ id: String, isNew: Bool, due: Date) -> DueCard {
            DueCard(
                vocabID: id,
                word: id,
                phonetic: nil,
                definitionPreview: nil,
                contexts: [],
                isNew: isNew,
                dueAt: due,
                effectiveDueAt: due,
                lookupCount: 0,
                priorityBoost: 0,
                stateLabel: isNew ? "New" : "Review",
                snapshot: CardSnapshot(dueAt: due)
            )
        }
        let now = Date()
        let reviews = (1...6).map { card("r\($0)", isNew: false, due: now.addingTimeInterval(Double($0))) }
        let newCards = (1...2).map { card("n\($0)", isNew: true, due: now.addingTimeInterval(Double(10 + $0))) }
        let queue = PriorityRanker.interleave(reviews: reviews, newCards: newCards, newCardRatio: 3)
        XCTAssertEqual(queue.count, 8)
        XCTAssertEqual(queue.prefix(3).map(\.id), ["r1", "r2", "r3"])
        XCTAssertEqual(queue[3].id, "n1")
        XCTAssertEqual(queue[4].id, "r4")
    }

    // MARK: CSV

    func testCSVParseHandlesQuotesNewlinesAndCommas() {
        let text = "\u{FEFF}a,b,c\r\n\"hello, world\",\"line1\nline2\",\"say \"\"hi\"\"\"\r\n"
        let rows = CSVCodec.parse(text)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0], ["a", "b", "c"])
        XCTAssertEqual(rows[1][0], "hello, world")
        XCTAssertEqual(rows[1][1], "line1\nline2")
        XCTAssertEqual(rows[1][2], "say \"hi\"")
    }

    func testCSVSerializeRoundTrip() {
        let rows = [["run", "run", "含,逗号 \"引号\"\n换行"]]
        let text = CSVCodec.serialize(header: ["word", "lemma", "custom_note"], rows: rows)
        let parsed = CSVCodec.parse(text)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[1][2], "含,逗号 \"引号\"\n换行")
    }

    // MARK: Preferences & license

    func testPreferencesDefaultsForMissingFields() {
        let json = Data("{\"clipboardFallbackEnabled\":false}".utf8)
        let prefs = PreferencesCodec.decode(json)
        XCTAssertFalse(prefs.clipboardFallbackEnabled)
        XCTAssertEqual(prefs.desiredRetention, 0.90, accuracy: 0.0001)
        XCTAssertEqual(prefs.dailyNewLimit, 10)
        XCTAssertEqual(prefs.dailyReviewLimit, 30)
        XCTAssertFalse(prefs.onboardingCompleted)
        XCTAssertTrue(PreferencesCodec.decode(nil) == AppPreferences())
    }

    func testPreferencesRoundTrip() {
        var prefs = AppPreferences()
        prefs.clipboardFallbackEnabled = false
        prefs.desiredRetention = 0.92
        prefs.dailyNewLimit = 15
        prefs.dailyReviewLimit = 45
        prefs.onboardingCompleted = true
        prefs.trialStartedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let decoded = PreferencesCodec.decode(PreferencesCodec.encode(prefs))
        XCTAssertEqual(decoded, prefs)
    }

    func testLicenseSignVerifyAndTamperRejection() throws {
        let pair = LicenseVerifier.generateTestKeyPair()
        let payload = LicensePayload(email: "test@example.com", variant: "standard", issuedAt: 1_700_000_000, licenseID: "LIC-1")
        let key = try LicenseVerifier.sign(payload: payload, privateKeyRawBase64: pair.privateKeyRawBase64)
        let verified = try LicenseVerifier.verify(key: key, publicKeyBase64: pair.publicKeyBase64)
        XCTAssertEqual(verified, payload)
        XCTAssertTrue(key.hasPrefix(LicenseVerifier.keyPrefix))
        let tampered = key.replacingOccurrences(of: ".", with: "x.")
        XCTAssertThrowsError(try LicenseVerifier.verify(key: tampered, publicKeyBase64: pair.publicKeyBase64))
    }

    func testLicenseStateMachineTrialExpiryAndLicense() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let start = now.addingTimeInterval(-3 * 86400)
        if case .trial(let days) = LicenseStateMachine.evaluate(trialStartedAt: start, licenseKey: nil, now: now) {
            XCTAssertEqual(days, 11)
        } else {
            XCTFail("Expected trial")
        }
        XCTAssertEqual(LicenseStateMachine.evaluate(trialStartedAt: now.addingTimeInterval(-15 * 86400), licenseKey: nil, now: now), .expired)
        let pair = LicenseVerifier.generateTestKeyPair()
        let key = try LicenseVerifier.sign(payload: LicensePayload(email: nil, variant: "standard", issuedAt: Int(now.timeIntervalSince1970), licenseID: "1"), privateKeyRawBase64: pair.privateKeyRawBase64)
        let state = LicenseStateMachine.evaluate(trialStartedAt: now.addingTimeInterval(-100 * 86400), licenseKey: key, publicKeyBase64: pair.publicKeyBase64, now: now)
        if case .licensed = state { } else { XCTFail("Expected licensed state") }
    }

    // MARK: UserStore

    private func makeStore(_ dir: URL) throws -> UserStore {
        try UserStore(path: dir.appendingPathComponent("user.sqlite").path)
    }

    func testCollectDeduplicatesLemmaAndContexts() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try makeStore(dir)
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        _ = try await store.recordLookup(query: "running", normalizedLemma: "run", queryType: "word", sourceApp: "Safari", now: now)
        _ = try await store.recordLookup(query: "running", normalizedLemma: "run", queryType: "word", sourceApp: "Safari", now: now)

        let first = try await store.collect(CollectRequest(
            word: "run", lemma: "run", phonetic: "rʌn",
            context: "I was running late.", contextTranslation: "我快迟到了。",
            sourceApp: "Safari", tags: ["cet4"], now: now
        ))
        XCTAssertTrue(first.isNew)
        XCTAssertTrue(first.contextAdded)
        XCTAssertEqual(first.lookupCount, 2)

        let sameContext = try await store.collect(CollectRequest(
            word: "run", lemma: "run", context: "I was running late.", sourceApp: "Safari", now: now.addingTimeInterval(10)
        ))
        XCTAssertFalse(sameContext.isNew)
        XCTAssertFalse(sameContext.contextAdded)

        let secondContext = try await store.collect(CollectRequest(
            word: "run", lemma: "run", context: "Run faster!", sourceApp: "Chrome", now: now.addingTimeInterval(20)
        ))
        XCTAssertFalse(secondContext.isNew)
        XCTAssertTrue(secondContext.contextAdded)

        let vocab = try await store.fetchVocab()
        XCTAssertEqual(vocab.count, 1)
        let contexts = try await store.contexts(for: first.vocabID)
        XCTAssertEqual(contexts.count, 2)
        XCTAssertEqual(vocab.first?.lookupCount, 2)
    }

    func testRecordLookupUpdatesExistingVocab() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try makeStore(dir)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let outcome = try await store.collect(CollectRequest(word: "apple", lemma: "apple", now: now))
        _ = try await store.recordLookup(query: "apples", normalizedLemma: "apple", queryType: "word", sourceApp: nil, now: now.addingTimeInterval(5))
        let info = try await store.lookupInfo(normalizedLemma: "apple")
        XCTAssertTrue(info.existsInVocab)
        XCTAssertEqual(info.vocabID, outcome.vocabID)
        XCTAssertEqual(info.lookupCount, 1)
        let item = try await store.fetchVocabItem(id: outcome.vocabID)
        XCTAssertEqual(item?.lookupCount, 1)
        XCTAssertGreaterThan(item?.priorityBoost ?? 0, 0)
    }

    func testReviewFlowAndUndo() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try makeStore(dir)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let collected = try await store.collect(CollectRequest(word: "ephemeral", lemma: "ephemeral", context: "An ephemeral moment.", now: now))
        let queue = try await store.fetchDueCards(now: now, config: SchedulerConfig(dailyNewLimit: 10, dailyReviewLimit: 30))
        XCTAssertEqual(queue.count, 1)
        XCTAssertTrue(queue[0].isNew)

        let outcome = try await store.applyReview(vocabID: collected.vocabID, rating: .good, mode: .flashcard, now: now, config: SchedulerConfig())
        XCTAssertEqual(outcome.cardBefore.state, CardState.new.rawValue)
        XCTAssertEqual(outcome.cardAfter.state, CardState.review.rawValue)
        XCTAssertGreaterThan(outcome.nextIntervalDays, 0)

        let afterQueue = try await store.fetchDueCards(now: now, config: SchedulerConfig())
        XCTAssertTrue(afterQueue.isEmpty)

        try await store.undoReview(outcome, now: now)
        let restoredQueue = try await store.fetchDueCards(now: now, config: SchedulerConfig())
        XCTAssertEqual(restoredQueue.count, 1)
        let stats = try await store.stats(now: now, config: SchedulerConfig())
        XCTAssertEqual(stats.todayReviews, 0)
    }

    func testDailyNewLimitAndPriorityOrdering() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try makeStore(dir)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        for i in 1...5 {
            let word = "word\(i)"
            _ = try await store.collect(CollectRequest(word: word, lemma: word, now: now.addingTimeInterval(Double(i))))
        }
        _ = try await store.recordLookup(query: "word1", normalizedLemma: "word1", queryType: "word", sourceApp: nil, now: now)
        _ = try await store.recordLookup(query: "word1", normalizedLemma: "word1", queryType: "word", sourceApp: nil, now: now)
        let config = SchedulerConfig(dailyNewLimit: 2, dailyReviewLimit: 10)
        let queue = try await store.fetchDueCards(now: now, config: config)
        XCTAssertEqual(queue.count, 2)
        XCTAssertEqual(queue.first?.word, "word1")
    }

    func testCSVExportImportAndBackup() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try makeStore(dir)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        _ = try await store.collect(CollectRequest(word: "run", lemma: "run", phonetic: "rʌn", context: "I run daily.", contextTranslation: "我每天跑步。", sourceApp: "Safari", tags: ["cet4"], now: now))
        _ = try await store.collect(CollectRequest(word: "apple", lemma: "apple", now: now.addingTimeInterval(5)))

        let csvURL = dir.appendingPathComponent("export.csv")
        let rows = try await store.exportCSV(to: csvURL, now: now)
        XCTAssertEqual(rows, 2)
        let csvText = try String(contentsOf: csvURL, encoding: .utf8)
        XCTAssertTrue(csvText.contains("word,lemma,phonetic,tags,custom_note,lookup_count,created_at,archived,context_sentence,context_translation,context_source_app,context_created_at"))
        XCTAssertTrue(csvText.contains("I run daily."))

        let importDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: importDir) }
        let fresh = try makeStore(importDir)
        let summary = try await fresh.importCSV(from: csvURL, now: now)
        XCTAssertEqual(summary.added, 2)
        XCTAssertEqual(summary.contextsAdded, 1)
        let imported = try await fresh.fetchVocab()
        XCTAssertEqual(imported.count, 2)
        let runItem = imported.first { $0.lemma == "run" }
        XCTAssertEqual(runItem?.tags, ["cet4"])
        let runContexts = try await fresh.contexts(for: runItem?.id ?? "")
        XCTAssertEqual(runContexts.count, 1)

        let backupURL = dir.appendingPathComponent("backup.sqlite")
        try await store.backup(to: backupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))
        let backupStore = try UserStore(path: backupURL.path)
        let backupVocab = try await backupStore.fetchVocab()
        XCTAssertEqual(backupVocab.count, 2)
    }

    func testCorruptDatabaseIsBackedUpNotOverwritten() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("user.sqlite").path
        try Data("not a sqlite database".utf8).write(to: URL(fileURLWithPath: path))
        let store = try UserStore.openRecovering(path: path)
        XCTAssertNotNil(store)
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(files.contains { $0.contains(".corrupt-") })
    }

    // MARK: Dictionary store

    private func makeDictionaryFixture(at url: URL) throws {
        let conn = try SQLiteConnection(path: url.path)
        let statements = [
            "CREATE TABLE dictionary_sources (id INTEGER PRIMARY KEY, pack_id TEXT NOT NULL, name TEXT NOT NULL, version TEXT, license TEXT NOT NULL, attribution TEXT NOT NULL)",
            "CREATE TABLE dictionary_entries (id INTEGER PRIMARY KEY, word TEXT NOT NULL, normalized_word TEXT NOT NULL, language TEXT NOT NULL DEFAULT 'en', phonetic_us TEXT, phonetic_uk TEXT, definition_zh TEXT, definition_en TEXT, exchange_raw TEXT, collins_level INTEGER, oxford_3000 INTEGER NOT NULL DEFAULT 0, bnc_rank INTEGER, frq_rank INTEGER, exam_tags TEXT, source_id INTEGER NOT NULL)",
            "CREATE TABLE word_forms (inflected_word TEXT NOT NULL, normalized_inflected TEXT NOT NULL, lemma TEXT NOT NULL, normalized_lemma TEXT NOT NULL, form_type TEXT, source_id INTEGER NOT NULL)",
            "CREATE TABLE word_relations (entry_id INTEGER NOT NULL, relation_type TEXT NOT NULL, related_word TEXT NOT NULL, source_id INTEGER NOT NULL)",
            "INSERT INTO dictionary_sources VALUES (1, 'ecdict-mini', 'ECDICT mini', '2026.01', 'MIT', 'ECDICT test attribution')",
            "INSERT INTO dictionary_entries (id, word, normalized_word, phonetic_us, definition_zh, definition_en, exchange_raw, collins_level, oxford_3000, bnc_rank, frq_rank, exam_tags, source_id) VALUES (1, 'run', 'run', 'rʌn', 'v. 跑；运行', 'move fast', 'p:ran/i:running', 5, 1, 100, 90, 'cet4,ielts', 1)",
            "INSERT INTO dictionary_entries (id, word, normalized_word, phonetic_us, definition_zh, definition_en, exchange_raw, collins_level, oxford_3000, bnc_rank, frq_rank, exam_tags, source_id) VALUES (2, 'apple', 'apple', 'ˈæpl', 'n. 苹果', 'a fruit', '', 3, 1, 1000, 900, 'cet4', 1)",
            "INSERT INTO word_forms VALUES ('running', 'running', 'run', 'run', 'i', 1)",
            "INSERT INTO word_forms VALUES ('ran', 'ran', 'run', 'run', 'p', 1)"
        ]
        for statement in statements { try conn.execute(statement) }
    }

    func testDictionaryLookupInflectionPrefixAndSources() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("dictionary.sqlite")
        try makeDictionaryFixture(at: url)
        let store = try DictionaryStore(path: url.path)

        let sources = await store.sources()
        XCTAssertEqual(sources.count, 1)
        XCTAssertEqual(sources.first?.license, "MIT")

        let exact = await store.lookup("run")
        XCTAssertEqual(exact.entry?.word, "run")
        XCTAssertEqual(exact.resolution.matchedBy, .exact)
        XCTAssertEqual(exact.entry?.source.packID, "ecdict-mini")
        XCTAssertEqual(exact.entry?.examTags, ["cet4", "ielts"])
        XCTAssertEqual(exact.entry?.phoneticUS, "rʌn")

        let inflected = await store.lookup("running")
        XCTAssertEqual(inflected.entry?.word, "run")
        XCTAssertEqual(inflected.resolution.lemma, "run")
        XCTAssertEqual(inflected.resolution.matchedBy, .inflectedForm)

        let upper = await store.lookup("APPLE")
        XCTAssertEqual(upper.entry?.word, "apple")
        XCTAssertEqual(upper.resolution.matchedBy, .caseInsensitive)

        let results = await store.search("run", limit: 10)
        XCTAssertEqual(results.first?.word, "run")

        let searchChinese = await store.search("苹果", limit: 10)
        XCTAssertTrue(searchChinese.contains { $0.word == "apple" })
    }

    // MARK: Text context helper

    func testSentenceAroundSelection() {
        let full = "This is the first sentence. It has a selected word inside it! And another one."
        let ns = full as NSString
        let range = ns.range(of: "selected")
        let sentence = ContextSentence.sentenceAround(selection: range, in: full)
        XCTAssertEqual(sentence, "It has a selected word inside it!")
    }

    func testPasswordManagerGuard() {
        XCTAssertTrue(PasswordManagerGuard.isExcluded(bundleID: "com.1password.1password"))
        XCTAssertTrue(PasswordManagerGuard.isExcluded(bundleID: "com.bitwarden.desktop"))
        XCTAssertFalse(PasswordManagerGuard.isExcluded(bundleID: "com.apple.Safari"))
        XCTAssertTrue(PasswordManagerGuard.isExcluded(bundleID: "com.example.custom", extra: ["com.example.custom"]))
    }

    // MARK: Word enrichment

    private func sampleEntry(word: String = "preview", exchange: String? = "p:previewed/d:previewed/i:previewing/3:previews") -> WordEntry {
        WordEntry(
            id: "test:\(word)",
            word: word,
            normalizedWord: word,
            phoneticUS: "ˈpriːvjuː",
            definitionZH: "n. 预览；预演\nv. 预览；预展",
            definitionEN: "an inspection or viewing of something before it is released",
            examTags: ["cet4", "ielts"],
            collinsLevel: 3,
            oxford3000: true,
            bncRank: 3000,
            source: DictionarySourceInfo(packID: "ecdict-mini", name: "ECDICT", license: "MIT", attribution: "test"),
            exchangeRaw: exchange,
            examples: [WordExample(en: "You can preview the page before printing.", zh: "打印前你可以预览此页。")]
        )
    }

    func testWordRootAnalyzerFindsPrefixAndRoot() {
        let prefixed = WordRootAnalyzer.analyze(word: "preview")
        XCTAssertTrue(prefixed.contains { $0.kind == .prefix && $0.text == "pre-" })
        let rooted = WordRootAnalyzer.analyze(word: "visible")
        XCTAssertTrue(rooted.contains { $0.kind == .root && $0.text == "vis" })
        XCTAssertTrue(rooted.contains { $0.kind == .suffix && $0.text == "-ible" })
        let fallback = WordRootAnalyzer.analyze(word: "cat")
        XCTAssertEqual(fallback.first?.kind, .note)
    }

    func testGrammarAdvisorParsesExchangeAndPos() {
        let entry = sampleEntry()
        let notes = GrammarAdvisor.notes(for: entry)
        XCTAssertTrue(notes.contains { $0.title == "动词变化" && $0.detail.contains("previewed") })
        XCTAssertTrue(notes.contains { $0.title == "词性分布" })
        XCTAssertTrue(notes.contains { $0.title == "考试范围" && $0.detail.contains("四级") })
        XCTAssertTrue(notes.contains { $0.title == "词频与分级" && $0.detail.contains("牛津 3000") })
    }

    func testWordLessonBuilderProducesFiveActs() {
        let entry = sampleEntry()
        let groups = DictionaryDefinitionFormatter.parseChinese(entry.definitionZH ?? "")
        let slides = WordLessonBuilder.build(for: entry, groups: groups)
        XCTAssertEqual(slides.count, 5)
        XCTAssertTrue(slides[0].kicker.contains("读音"))
        XCTAssertTrue(slides[2].lines.contains { $0.contains("前缀") })
        XCTAssertTrue(slides[4].kicker.contains("随堂小测"))
        XCTAssertTrue(slides[4].lines.first?.contains("____") ?? false)
    }

    // MARK: Learning modes / history / document extraction

    func testApplyReviewSupportsSpellingListeningSpeaking() async throws {
        let dir = try makeTempDir()
        let store = try UserStore(path: dir.appendingPathComponent("user.sqlite").path)
        let collected = try await store.collect(CollectRequest(word: "preview", lemma: "preview"))
        let spelling = try await store.applyReview(vocabID: collected.vocabID, rating: .good, mode: .spelling, now: Date())
        XCTAssertEqual(spelling.mode, .spelling)
        let listening = try await store.applyReview(vocabID: collected.vocabID, rating: .easy, mode: .listening, now: Date().addingTimeInterval(3600))
        XCTAssertEqual(listening.mode, .listening)
        let speaking = try await store.applyReview(vocabID: collected.vocabID, rating: .hard, mode: .speaking, now: Date().addingTimeInterval(7200))
        XCTAssertEqual(speaking.mode, .speaking)
        try await store.undoReview(speaking, now: Date().addingTimeInterval(7300))
    }

    func testMigrationFromV1ExpandsReviewModes() async throws {
        let dir = try makeTempDir()
        let path = dir.appendingPathComponent("legacy.sqlite").path
        _ = try UserStore(path: path)
        let conn = try SQLiteConnection(path: path)
        try conn.execute("PRAGMA foreign_keys=OFF")
        try conn.execute("DROP TABLE review_logs")
        try conn.execute("""
            CREATE TABLE review_logs (
                id TEXT PRIMARY KEY,
                vocab_id TEXT NOT NULL,
                rating INTEGER NOT NULL CHECK (rating BETWEEN 1 AND 4),
                mode TEXT NOT NULL CHECK (mode IN ('flashcard','cloze')),
                duration_ms INTEGER,
                was_new INTEGER NOT NULL DEFAULT 0,
                scheduled_days_after INTEGER,
                stability_after REAL,
                reviewed_at INTEGER NOT NULL
            )
            """)
        try conn.execute("CREATE INDEX idx_review_logs_time ON review_logs(reviewed_at)")
        try conn.execute("PRAGMA user_version = 1")
        let migrated = try UserStore(path: path)
        let collected = try await migrated.collect(CollectRequest(word: "migrate", lemma: "migrate"))
        let outcome = try await migrated.applyReview(vocabID: collected.vocabID, rating: .good, mode: .listening, now: Date())
        XCTAssertEqual(outcome.mode, .listening)
        let choiceOutcome = try await migrated.applyReview(vocabID: collected.vocabID, rating: .good, mode: .choice, now: Date())
        XCTAssertEqual(choiceOutcome.mode, .choice)
        XCTAssertEqual(choiceOutcome.rating, .good)
        let versionRow = try conn.query("PRAGMA user_version").first
        XCTAssertEqual(versionRow?.int("user_version"), 4)
    }

    func testTranslationHistoryRoundTrip() async throws {
        let dir = try makeTempDir()
        let store = try UserStore(path: dir.appendingPathComponent("history.sqlite").path)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try await store.saveTranslation(sourceLang: "en", targetLang: "zh-Hans", engine: "apple",
                                       sourceText: "Hello world", resultText: "你好，世界", now: now)
        try await store.saveTranslation(sourceLang: "en", targetLang: "zh-Hans", engine: "apple",
                                       sourceText: "Hello world", resultText: "你好，世界", now: now.addingTimeInterval(10))
        try await store.saveTranslation(sourceLang: "zh-Hans", targetLang: "en", engine: "apple",
                                       sourceText: "早上好", resultText: "Good morning", now: now.addingTimeInterval(20))
        let items = try await store.recentTranslations(limit: 10)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items.first?.sourceText, "早上好")
        XCTAssertEqual(items.last?.resultText, "你好，世界")
        try await store.clearTranslationHistory()
        let cleared = try await store.recentTranslations(limit: 10)
        XCTAssertTrue(cleared.isEmpty)
    }

    func testDocumentExtractorPlainTextAndUnsupported() throws {
        let dir = try makeTempDir()
        let txt = dir.appendingPathComponent("sample.md")
        try "# Title\n\nHello world.".write(to: txt, atomically: true, encoding: .utf8)
        let doc = try DocumentTextExtractor.extract(from: txt)
        XCTAssertEqual(doc.fileName, "sample.md")
        XCTAssertTrue(doc.text.contains("Hello world"))
        let bad = dir.appendingPathComponent("sample.xyz")
        try "x".write(to: bad, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try DocumentTextExtractor.extract(from: bad))
    }

    func testVocabFilterTodayAndDue() async throws {
        let dir = try makeTempDir()
        let store = try UserStore(path: dir.appendingPathComponent("filters.sqlite").path)
        let now = Date()
        _ = try await store.collect(CollectRequest(word: "alpha", lemma: "alpha", now: now))
        let today = try await store.fetchVocab(filter: .today, now: now)
        XCTAssertEqual(today.map(\.word), ["alpha"])
        let tomorrow = try await store.fetchVocab(filter: .today, now: now.addingTimeInterval(2 * 86400))
        XCTAssertTrue(tomorrow.isEmpty)
    }
    // MARK: Neural speech

    func testSpeechLanguageRouter() {
        XCTAssertFalse(SpeechLanguageRouter.requiresSystemVoice(for: "Hello world"))
        XCTAssertTrue(SpeechLanguageRouter.requiresSystemVoice(for: "你好"))
        XCTAssertTrue(SpeechLanguageRouter.requiresSystemVoice(for: "こんにちは"))
        XCTAssertTrue(SpeechLanguageRouter.requiresSystemVoice(for: "안녕하세요"))
        XCTAssertEqual(SpeechLanguageRouter.systemLanguageCode(for: "Hello", preferredEnglishAccent: "en-GB"), "en-GB")
        XCTAssertEqual(SpeechLanguageRouter.systemLanguageCode(for: "你好", preferredEnglishAccent: "en-US"), "zh-CN")
    }

    func testNeuralSpeechVoiceRawValues() {
        XCTAssertEqual(NeuralSpeechVoice.heart.rawValue, "af_heart")
        XCTAssertEqual(NeuralSpeechVoice.michael.rawValue, "am_michael")
        XCTAssertEqual(NeuralSpeechVoice.allCases.count, 2)
    }

    // MARK: External examples

    func testExternalExampleParserCSV() throws {
        let dir = try makeTempDir()
        let url = dir.appendingPathComponent("examples.csv")
        let csv = "Word,Meaning,Example,Translation\nabandon,放弃,He decided to abandon the plan.,他决定放弃这个计划。\n"
        try csv.write(to: url, atomically: true, encoding: .utf8)
        let parsed = try ExternalExampleParser.parseFile(url: url)
        XCTAssertEqual(parsed.seeds.count, 1)
        XCTAssertEqual(parsed.seeds.first?.word, "abandon")
        XCTAssertEqual(parsed.seeds.first?.translation, "他决定放弃这个计划。")
    }

    func testUserStoreExternalExamplesRoundTrip() async throws {
        let dir = try makeTempDir()
        let store = try UserStore(path: dir.appendingPathComponent("user.sqlite").path)
        let seeds = [ExternalExampleSeed(word: "run", sentence: "I run every morning.", translation: "我每天早上跑步。", source: "测试包")]
        let inserted = try await store.saveExternalExamples(seeds, packName: "测试包", now: Date())
        XCTAssertEqual(inserted, 1)
        let examples = try await store.userExamples(for: "run")
        XCTAssertEqual(examples.first?.en, "I run every morning.")
        XCTAssertEqual(examples.first?.category, "外部导入")
        let cleared = try await store.clearExternalExamples()
        XCTAssertEqual(cleared, 1)
    }

    // MARK: AI BYOK

    func testAIProviderAndTaskCatalog() {
        XCTAssertEqual(AIProviderKind.allCases.count, 4)
        XCTAssertFalse(AIProviderKind.embedded.requiresAPIKey)
        XCTAssertTrue(AIProviderKind.embedded.isOnDeviceOffline)
        XCTAssertTrue(AIProviderKind.openAICompatible.requiresAPIKey)
        XCTAssertFalse(AIProviderKind.ollama.requiresAPIKey)
        XCTAssertEqual(AITaskType.allCases.count, 10)
        XCTAssertTrue(AITaskType.learningSummary.systemPrompt.contains("改善建议"))
        XCTAssertTrue(AITaskType.learningSummary.userMessage(input: "生词总数：1", context: "").contains("学习数据"))
        let message = AITaskType.wordExplanation.userMessage(input: "abandon", context: "四级词汇")
        XCTAssertTrue(message.contains("abandon"))
        XCTAssertTrue(message.contains("四级词汇"))
        XCTAssertTrue(AITaskType.wordExplanation.systemPrompt.contains("词根词缀"))
        XCTAssertTrue(AITaskType.wordExplanation.systemPrompt.contains("近义词"))
        XCTAssertTrue(AITaskType.followUp.systemPrompt.contains("追问"))
        let followUpMessage = AITaskType.followUp.userMessage(input: "再给两个例句", context: "上文讲解结果")
        XCTAssertTrue(followUpMessage.contains("用户追问"))
        XCTAssertTrue(followUpMessage.contains("上文 AI 结果"))
        XCTAssertTrue(AIQuizEngine.systemPrompt(for: .contextCloze).contains("____"))
        XCTAssertTrue(AIQuizEngine.systemPrompt(for: .usageJudgment).contains("is_correct"))
    }

    func testLearningSummaryPayloadContainsKeySignals() {
        var stats = VocabStats()
        stats.totalVocab = 12
        stats.dueReview = 3
        stats.todayReviews = 5
        stats.streakDays = 4
        stats.retentionEstimate = 0.9
        stats.contextsCount = 2
        var extended = ExtendedStats()
        extended.cardStates = CardStateBreakdown(newCount: 1, learningCount: 2, reviewCount: 5, masteredCount: 4)
        extended.ratingBreakdown = RatingBreakdown(again: 2, hard: 1, good: 8, easy: 3)
        extended.hardestWords = [HardWordStat(vocabID: "1", word: "efficient", againCount: 3, lastReviewAt: nil)]
        let points = [DailyReviewPoint(dayKey: "2026-12-30", date: Date(), count: 9, againCount: 2)]
        let payload = LearningSummaryPayload.build(stats: stats, dailyPoints: points, extendedStats: extended)
        XCTAssertTrue(payload.data.contains("生词总数：12"))
        XCTAssertTrue(payload.data.contains("efficient(Again 3次)"))
        XCTAssertTrue(payload.data.contains("2026-12-30"))
        XCTAssertEqual(payload.fingerprint, payload.data)
    }

    func testAIClientCacheKeyDeterministic() {
        let a = AIClient.cacheKey(task: .explainContext, provider: .openAICompatible,
                                  baseURL: "https://api.openai.com/v1", model: "gpt-4o-mini",
                                  input: "Hello world", context: "ctx")
        let b = AIClient.cacheKey(task: .explainContext, provider: .openAICompatible,
                                  baseURL: "https://api.openai.com/v1", model: "gpt-4o-mini",
                                  input: "  Hello world  ", context: "ctx")
        let c = AIClient.cacheKey(task: .explainContext, provider: .openAICompatible,
                                  baseURL: "https://api.openai.com/v1", model: "gpt-4o",
                                  input: "Hello world", context: "ctx")
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
        XCTAssertEqual(a.count, 64)
    }

    func testPreferencesAIFieldsRoundTrip() {
        XCTAssertEqual(AppPreferences().aiProvider, "embedded")
        XCTAssertEqual(AppPreferences().aiBaseURL, "local://llama.cpp")
        var prefs = AppPreferences()
        prefs.aiProvider = "anthropic"
        prefs.aiBaseURL = "https://api.anthropic.com"
        prefs.aiModel = "claude-3-5-haiku-latest"
        let decoded = PreferencesCodec.decode(PreferencesCodec.encode(prefs))
        XCTAssertEqual(decoded.aiProvider, "anthropic")
        XCTAssertEqual(decoded.aiBaseURL, "https://api.anthropic.com")
        XCTAssertEqual(decoded.aiModel, "claude-3-5-haiku-latest")

        // 未主动启用过 AI 的旧版默认配置自动升级为零配置内置 0.6B
        let legacyDefault = PreferencesCodec.decode(Data("{\"aiEnabled\":false,\"aiProvider\":\"openai\",\"aiBaseURL\":\"https://api.openai.com/v1\",\"aiModel\":\"gpt-4o-mini\"}".utf8))
        XCTAssertEqual(legacyDefault.aiProvider, "embedded")
        XCTAssertEqual(legacyDefault.aiBaseURL, "local://llama.cpp")

        // 主动启用并选择云端服务的旧配置保持原选择
        let legacyCloud = PreferencesCodec.decode(Data("{\"aiEnabled\":true,\"aiProvider\":\"openai\",\"aiBaseURL\":\"https://api.openai.com/v1\",\"aiModel\":\"gpt-4o-mini\"}".utf8))
        XCTAssertEqual(legacyCloud.aiProvider, "openai")

        let legacy = PreferencesCodec.decode(Data("{\"clipboardFallbackEnabled\":false}".utf8))
        XCTAssertEqual(legacy.aiProvider, "embedded")
    }

    func testUserStoreAICacheRoundTrip() async throws {
        let dir = try makeTempDir()
        let store = try UserStore(path: dir.appendingPathComponent("user.sqlite").path)
        let key = AIClient.cacheKey(task: .wordExplanation, provider: .openAICompatible,
                                    baseURL: "https://api.openai.com/v1", model: "gpt-4o-mini",
                                    input: "abandon", context: "")
        let saved = try await store.saveAIResult(cacheKey: key, taskType: "wordExplanation",
                                                 model: "gpt-4o-mini", sourceHash: "hash",
                                                 resultMarkdown: "AI 讲解结果")
        XCTAssertTrue(saved)
        let cached = try await store.aiCachedResult(cacheKey: key)
        XCTAssertEqual(cached, "AI 讲解结果")
        let cleared = try await store.clearAICache()
        XCTAssertEqual(cleared, 1)
        let after = try await store.aiCachedResult(cacheKey: key)
        XCTAssertNil(after)
    }

    func testOllamaLocalModelParsing() {
        let json = """
        {"models":[{"name":"qwen2.5:7b","modified_at":"2026-01-01T00:00:00Z","size":123456},{"name":"llama3.2:latest","size":7890},{"model":"qwen2.5:7b"}]}
        """
        let models = AIClient.parseOllamaModels(data: Data(json.utf8))
        XCTAssertEqual(models.map(\.name), ["llama3.2:latest", "qwen2.5:7b"])
        XCTAssertEqual(models.first?.sizeBytes, 7890)
        XCTAssertTrue(AIClient.parseOllamaModels(data: Data("{}".utf8)).isEmpty)
    }

    func testDesignSystemPreferencesDefaultsAndRoundTrip() {
        let legacy = PreferencesCodec.decode(Data("{\"appearance\":\"dark\"}".utf8))
        XCTAssertEqual(legacy.appearance, "dark")
        XCTAssertEqual(legacy.accentStyle, "indigo")
        XCTAssertEqual(legacy.fontScale, "standard")
        XCTAssertEqual(legacy.fontScaleMultiplier, 1.0)
        XCTAssertEqual(legacy.defaultHomeSection, "translate")
        XCTAssertEqual(legacy.translateSourceRatio, 0.26, accuracy: 0.001)
        XCTAssertTrue(legacy.customHotKeys.isEmpty)

        var custom = AppPreferences()
        custom.accentStyle = "system"
        custom.fontScale = "large"
        custom.defaultHomeSection = "today"
        custom.customHotKeys["selection"] = CustomHotKey(keyCode: 2, modifiers: 2048)
        let decoded = PreferencesCodec.decode(PreferencesCodec.encode(custom))
        XCTAssertEqual(decoded.accentStyle, "system")
        XCTAssertEqual(decoded.fontScale, "large")
        XCTAssertEqual(decoded.fontScaleMultiplier, 1.15)
        XCTAssertEqual(decoded.defaultHomeSection, "today")
        XCTAssertEqual(decoded.customHotKeys["selection"], CustomHotKey(keyCode: 2, modifiers: 2048))
    }

    func testFSRSIntervalFormatting() {
        XCTAssertEqual(FSRSScheduler.formatIntervalDays(0), "< 10 分钟")
        XCTAssertEqual(FSRSScheduler.formatIntervalDays(1), "1 天")
        XCTAssertEqual(FSRSScheduler.formatIntervalDays(8), "8 天")
        XCTAssertEqual(FSRSScheduler.formatIntervalDays(36), "1.2 月")
        XCTAssertEqual(FSRSScheduler.formatIntervalDays(365), "12 月")
    }

    func testVocabUndoBatchSavedSentencesAndExtendedStats() async throws {
        let dir = try makeTempDir()
        let store = try UserStore(path: dir.appendingPathComponent("user.sqlite").path)
        let now = Date()

        let c1 = try await store.collect(CollectRequest(word: "efficient", lemma: "efficient", normalizedLemma: "efficient", context: "It is efficient.", sourceApp: "Safari", tags: ["CET6"], now: now))
        let c2 = try await store.collect(CollectRequest(word: "abandon", lemma: "abandon", normalizedLemma: "abandon", context: "Never abandon hope.", sourceApp: "Preview", tags: ["IELTS"], now: now))

        // Undo delete
        try await store.deleteVocab(vocabID: c1.vocabID, now: now)
        let afterDelete = try await store.fetchVocab(filter: .active)
        XCTAssertEqual(afterDelete.count, 1)
        try await store.restoreVocab(vocabID: c1.vocabID, now: now)
        let afterRestore = try await store.fetchVocab(filter: .active)
        XCTAssertEqual(afterRestore.count, 2)

        // Batch add tag & fetchAllTags
        try await store.batchAddTag(vocabIDs: [c1.vocabID, c2.vocabID], tag: "高频", now: now)
        let tags = try await store.fetchAllTags()
        XCTAssertEqual(tags.first?.tag, "高频")
        XCTAssertEqual(tags.first?.count, 2)

        // Filter counts & card meta
        let counts = try await store.fetchFilterCounts(now: now)
        XCTAssertEqual(counts[.active], 2)
        let meta = try await store.fetchVocabCardMeta()
        XCTAssertEqual(meta.count, 2)

        // Review logs & extended stats
        let scheduler = FSRSScheduler()
        _ = try await store.applyReview(vocabID: c1.vocabID, rating: .again, mode: .flashcard, now: now, config: SchedulerConfig(), scheduler: scheduler)
        _ = try await store.applyReview(vocabID: c2.vocabID, rating: .good, mode: .flashcard, now: now, config: SchedulerConfig(), scheduler: scheduler)
        let logs = try await store.fetchReviewLogs(for: c1.vocabID)
        XCTAssertEqual(logs.count, 1)
        XCTAssertEqual(logs.first?.rating, .again)

        let ext = try await store.fetchExtendedStats(days: 30, now: now)
        XCTAssertEqual(ext.ratingBreakdown.again, 1)
        XCTAssertEqual(ext.ratingBreakdown.good, 1)
        XCTAssertEqual(ext.hardestWords.first?.word, "efficient")
        XCTAssertEqual(ext.topSourceApps.count, 2)

        // Saved sentences fetch + delete + restore
        let sent = try await store.saveSentence(text: "Practice makes perfect.", translation: "熟能生巧。", sourceApp: "LexiFlow", now: now)
        XCTAssertNotNil(sent)
        var sentences = try await store.fetchSavedSentences()
        XCTAssertEqual(sentences.count, 1)
        try await store.deleteSavedSentence(id: sent!.id, now: now)
        sentences = try await store.fetchSavedSentences()
        XCTAssertEqual(sentences.count, 0)
        try await store.restoreSavedSentence(id: sent!.id, now: now)
        sentences = try await store.fetchSavedSentences()
        XCTAssertEqual(sentences.count, 1)
    }

    func testAIEndpointNormalization() throws {
        XCTAssertEqual(
            try AIClient.resolveChatEndpoint(provider: .openAICompatible, rawBaseURL: "https://api.openai.com").absoluteString,
            "https://api.openai.com/v1/chat/completions"
        )
        XCTAssertEqual(
            try AIClient.resolveChatEndpoint(provider: .openAICompatible, rawBaseURL: "https://api.openai.com/v1/").absoluteString,
            "https://api.openai.com/v1/chat/completions"
        )
        XCTAssertEqual(
            try AIClient.resolveChatEndpoint(provider: .openAICompatible, rawBaseURL: "https://proxy.example.com/v1/chat/completions").absoluteString,
            "https://proxy.example.com/v1/chat/completions"
        )
        XCTAssertEqual(
            try AIClient.resolveChatEndpoint(provider: .anthropic, rawBaseURL: "https://api.anthropic.com").absoluteString,
            "https://api.anthropic.com/v1/messages"
        )
        XCTAssertEqual(
            try AIClient.resolveChatEndpoint(provider: .anthropic, rawBaseURL: "https://api.anthropic.com/v1").absoluteString,
            "https://api.anthropic.com/v1/messages"
        )
        XCTAssertEqual(
            try AIClient.resolveChatEndpoint(provider: .ollama, rawBaseURL: "http://localhost:11434/v1/").absoluteString,
            "http://localhost:11434/api/chat"
        )
        XCTAssertEqual(
            try AIClient.resolveOllamaTagsEndpoint(rawBaseURL: "http://localhost:11434/v1").absoluteString,
            "http://localhost:11434/api/tags"
        )
        XCTAssertEqual(
            try AIClient.resolveOllamaTagsEndpoint(rawBaseURL: "http://localhost:11434/api/chat").absoluteString,
            "http://localhost:11434/api/tags"
        )
        XCTAssertThrowsError(try AIClient.resolveChatEndpoint(provider: .openAICompatible, rawBaseURL: "not-a-url"))
    }

    func testAIStreamAndFullResponseParsing() throws {
        // Ollama NDJSON streaming chunks + done
        let ollamaChunk = try AIClient.parseStreamLine(
            #"{"model":"llama3.2","message":{"role":"assistant","content":"你好"},"done":false}"#,
            provider: .ollama
        )
        XCTAssertEqual(ollamaChunk, "你好")
        let ollamaDone = try AIClient.parseStreamLine(
            #"{"model":"llama3.2","message":{"role":"assistant","content":""},"done":true}"#,
            provider: .ollama
        )
        XCTAssertNil(ollamaDone)
        XCTAssertThrowsError(
            try AIClient.parseStreamLine(#"{"error":"model not found"}"#, provider: .ollama)
        ) { error in
            XCTAssertEqual(error as? AIError, .serverError("model not found"))
        }

        // OpenAI SSE & Anthropic SSE
        let openAIChunk = try AIClient.parseStreamLine(
            #"data: {"choices":[{"delta":{"content":"hello"}}]}"#,
            provider: .openAICompatible
        )
        XCTAssertEqual(openAIChunk, "hello")
        XCTAssertNil(try AIClient.parseStreamLine("data: [DONE]", provider: .openAICompatible))

        let anthropicChunk = try AIClient.parseStreamLine(
            #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"world"}}"#,
            provider: .anthropic
        )
        XCTAssertEqual(anthropicChunk, "world")

        // Full response rejects JSON error payload and handles multi-line NDJSON fallback
        XCTAssertThrowsError(
            try AIClient.parseFullResponse(Data(#"{"error":{"message":"invalid api key"}}"#.utf8), provider: .openAICompatible)
        ) { error in
            XCTAssertEqual(error as? AIError, .serverError("invalid api key"))
        }
        let ndjson = """
        {"message":{"content":"Hi "},"done":false}
        {"message":{"content":"there"},"done":false}
        {"done":true}
        """
        XCTAssertEqual(try AIClient.parseFullResponse(Data(ndjson.utf8), provider: .ollama), "Hi there")
    }

    func testUserStoreFilterCountsSingleQuery() async throws {
        let dir = try makeTempDir()
        let store = try UserStore(path: dir.appendingPathComponent("counts.sqlite").path)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let yesterday = now.addingTimeInterval(-86_400)

        let c1 = try await store.collect(CollectRequest(word: "active1", lemma: "active1", normalizedLemma: "active1", now: now))
        let c2 = try await store.collect(CollectRequest(word: "archived1", lemma: "archived1", normalizedLemma: "archived1", now: yesterday))
        let c3 = try await store.collect(CollectRequest(word: "due1", lemma: "due1", normalizedLemma: "due1", now: yesterday))

        try await store.setArchived(vocabID: c2.vocabID, archived: true, now: now)
        _ = try await store.applyReview(vocabID: c3.vocabID, rating: .again, mode: .flashcard, now: yesterday)

        let counts = try await store.fetchFilterCounts(now: now)
        XCTAssertEqual(counts[.all], 3)
        XCTAssertEqual(counts[.active], 2)
        XCTAssertEqual(counts[.archived], 1)
        XCTAssertEqual(counts[.today], 1)
        XCTAssertEqual(counts[.due], 1)
        XCTAssertEqual(counts[.mastered], 0)
        _ = c1
    }

    func testLocalLLMPromptAndOutputFilter() {
        let prompt = LocalLLMPromptFormatter.formatQwen3Chat(system: "系统提示", user: "解释 efficient")
        XCTAssertTrue(prompt.contains("<|im_start|>system"))
        XCTAssertTrue(prompt.contains("/no_think"))
        XCTAssertTrue(prompt.contains("<think>\n\n</think>\n"))

        // 跨分片剥离 <think>...</think> 与 <|im_end|>
        var filter = LocalLLMOutputFilter()
        let chunks = ["  \n<thi", "nk>内部思考", "过程</thi", "nk>\n**核心释义**：高效的", "<|im_", "end|>多余尾巴"]
        var out = ""
        for c in chunks {
            out += filter.push(c)
        }
        out += filter.finish()
        XCTAssertEqual(out, "**核心释义**：高效的")
    }

    func testLocalLLMGGUFMagicValidationAndMissingModelError() async throws {
        let dir = try makeTempDir()
        let good = dir.appendingPathComponent("valid.gguf")
        var goodData = Data([0x47, 0x47, 0x55, 0x46]) // "GGUF"
        goodData.append(Data(repeating: 0x00, count: 1024))
        try goodData.write(to: good)
        XCTAssertEqual(LocalLLMModelManager.validateGGUFFile(at: good, minBytes: 512), 1028)

        let bad = dir.appendingPathComponent("bad.gguf")
        try Data("NOT_GGUF_HEADER_PADDING".utf8).write(to: bad)
        XCTAssertNil(LocalLLMModelManager.validateGGUFFile(at: bad, minBytes: 4))

        let engine = EmbeddedLLMEngine(idleTimeoutSeconds: 10)
        let missing = dir.appendingPathComponent("missing.gguf")
        do {
            _ = try await engine.ping(modelURL: missing)
            XCTFail("Expected modelNotInstalled error")
        } catch let err as LocalLLMError {
            XCTAssertEqual(err, .modelNotInstalled)
        }
    }

    func testEmbeddedLLMLiveInferenceIfModelPresent() async throws {
        let modelURL = LocalLLMModelManager.defaultDirectory()
            .appendingPathComponent(LocalLLMModelSpec.qwen3_0_6B.fileName)
        guard FileManager.default.fileExists(atPath: modelURL.path) else {
            throw XCTSkip("Qwen3-0.6B-Q4_K_M.gguf 未下载，跳过实机 Metal 推理集成测试")
        }
        let engine = EmbeddedLLMEngine(idleTimeoutSeconds: 30)
        let ping = try await engine.ping(modelURL: modelURL)
        XCTAssertFalse(ping.reply.isEmpty)
        XCTAssertGreaterThan(ping.latencyMs, 0)

        var output = ""
        for try await chunk in await engine.stream(
            modelURL: modelURL,
            system: AITaskType.wordExplanation.systemPrompt + "\n输出请控制在 160 字以内。",
            user: AITaskType.wordExplanation.userMessage(input: "efficient", context: "adj. 高效的"),
            maxTokens: 160,
            greedy: false
        ) {
            output += chunk
        }
        XCTAssertFalse(output.trimmed.isEmpty)
        XCTAssertFalse(output.contains("<think>"))
        XCTAssertFalse(output.contains("<|im_end|>"))
        await engine.unload()
        let loadedAfterUnload = await engine.isLoaded
        XCTAssertFalse(loadedAfterUnload)
        print("[LIVE Qwen3-0.6B] ping=\(ping.reply) (\(ping.latencyMs)ms)\n\(output)")
    }

    func testAIQuizParserAllQuestionTypesAndFallback() throws {
        let seed = AIQuizSeedWord(
            vocabID: "v1",
            word: "efficient",
            phonetic: "ɪˈfɪʃnt",
            definitionZH: "adj. 高效的；有效率的",
            exampleEN: "The new system is very efficient.",
            synonyms: ["effective", "productive"]
        )
        let pool = [
            seed,
            AIQuizSeedWord(vocabID: "v2", word: "abandon", definitionZH: "v. 放弃；抛弃"),
            AIQuizSeedWord(vocabID: "v3", word: "maintain", definitionZH: "v. 维持；保养"),
            AIQuizSeedWord(vocabID: "v4", word: "evident", definitionZH: "adj. 明显的")
        ]

        // 1. Markdown-fenced context cloze JSON
        let clozeRaw = """
        ```json
        {"sentence":"This workflow is much more ____ than before.","options":["efficient","abandon","maintain","evident"],"answer":"efficient","explanation":"表示流程更高效。"}
        ```
        """
        let clozeQ = try XCTUnwrap(AIQuizEngine.parseAIResponse(clozeRaw, seed: seed, type: .contextCloze, distractorPool: pool, shuffleSeed: 42))
        XCTAssertEqual(clozeQ.type, .contextCloze)
        XCTAssertEqual(clozeQ.options.count, 4)
        XCTAssertEqual(clozeQ.options[clozeQ.correctIndex], "efficient")
        XCTAssertTrue(clozeQ.generatedByAI)

        // 2. Meaning choice JSON
        let meaningRaw = #"{"sentence":"She is an efficient manager.","options":["高效的","放弃","明显的","维持"],"answer":"高效的","explanation":"指高效的管理者。"}"#
        let meaningQ = try XCTUnwrap(AIQuizEngine.parseAIResponse(meaningRaw, seed: seed, type: .meaningChoice, distractorPool: pool, shuffleSeed: 7))
        XCTAssertEqual(meaningQ.options[meaningQ.correctIndex], "高效的")

        // 3. Spelling fill JSON & case-insensitive check
        let spellRaw = #"{"sentence":"We need an efficient plan.","hint":"高效的","answer":"efficient","explanation":"我们需要一个高效计划。"}"#
        let spellQ = try XCTUnwrap(AIQuizEngine.parseAIResponse(spellRaw, seed: seed, type: .spellingFill, distractorPool: pool))
        XCTAssertTrue(spellQ.sentence?.contains("____") == true)
        XCTAssertTrue(spellQ.isTypingCorrect(" Efficient "))
        XCTAssertFalse(spellQ.isTypingCorrect("effective"))

        // 4. Usage judgment JSON
        let judgeRaw = #"{"sentence":"He efficient the report yesterday.","is_correct":false,"explanation":"efficient 是形容词，不能直接作及物动词。"}"#
        let judgeQ = try XCTUnwrap(AIQuizEngine.parseAIResponse(judgeRaw, seed: seed, type: .usageJudgment, distractorPool: pool))
        XCTAssertEqual(judgeQ.correctIndex, 1)
        XCTAssertEqual(judgeQ.expectedAnswer, "用法有误")

        // 5. Malformed AI output -> returns nil and fallback succeeds
        XCTAssertNil(AIQuizEngine.parseAIResponse("not json at all", seed: seed, type: .contextCloze, distractorPool: pool))
        let fb = AIQuizEngine.fallbackQuestion(for: seed, type: .contextCloze, distractorPool: pool, shuffleSeed: 1)
        XCTAssertFalse(fb.generatedByAI)
        XCTAssertEqual(fb.options.count, 4)
        XCTAssertEqual(fb.options[fb.correctIndex], "efficient")
    }

    func testUserStoreFetchRecentLearnedVocabScopes() async throws {
        let dir = try makeTempDir()
        let store = try UserStore(path: dir.appendingPathComponent("quiz_scopes.sqlite").path)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let old = now.addingTimeInterval(-3 * 86_400)

        let c1 = try await store.collect(CollectRequest(word: "recent", lemma: "recent", normalizedLemma: "recent", now: old))
        let c2 = try await store.collect(CollectRequest(word: "weak", lemma: "weak", normalizedLemma: "weak", now: old))
        let c3 = try await store.collect(CollectRequest(word: "todayword", lemma: "todayword", normalizedLemma: "todayword", now: now))

        _ = try await store.applyReview(vocabID: c2.vocabID, rating: .again, mode: .flashcard, now: now.addingTimeInterval(-60))
        _ = try await store.applyReview(vocabID: c1.vocabID, rating: .good, mode: .flashcard, now: now)

        let recent = try await store.fetchRecentLearnedVocab(scope: .recentLearned, limit: 5, now: now)
        XCTAssertEqual(recent.count, 3)
        XCTAssertTrue(recent.prefix(2).map(\.word).contains("recent"))

        let weak = try await store.fetchRecentLearnedVocab(scope: .weakWords, limit: 5, now: now)
        XCTAssertEqual(weak.first?.word, "weak")

        let today = try await store.fetchRecentLearnedVocab(scope: .todayAdded, limit: 5, now: now)
        XCTAssertEqual(today.map(\.word), ["todayword"])
        _ = c3
    }

}

