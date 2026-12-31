import XCTest
@testable import LexiFlowCore

final class BackupAndPerformanceTests: XCTestCase {

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lexiflow-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testBackupAndRestoreRoundTrip() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbPath = dir.appendingPathComponent("user_data.sqlite").path
        let backupURL = dir.appendingPathComponent("snapshot.sqlite")
        let store = try UserStore(path: dbPath)

        // 1. 写入初始数据并备份
        _ = try await store.collect(CollectRequest(
            word: "resilient",
            lemma: "resilient",
            context: "She is remarkably resilient in the face of adversity."
        ))
        _ = try await store.collect(CollectRequest(
            word: "pragmatic",
            lemma: "pragmatic",
            context: "We need a pragmatic approach to this problem."
        ))
        try await store.backup(to: backupURL)

        // 2. 篡改当前库：新增一词并删除 resilient
        _ = try await store.collect(CollectRequest(word: "ephemeral", lemma: "ephemeral"))
        let beforeItems = try await store.fetchVocab(filter: .all)
        XCTAssertEqual(beforeItems.count, 3)
        if let resilient = beforeItems.first(where: { $0.lemma == "resilient" }) {
            try await store.deleteVocab(vocabID: resilient.id)
        }
        let afterDelete = try await store.fetchVocab(filter: .all)
        XCTAssertEqual(afterDelete.count, 2)

        // 3. 恢复备份并验证无损还原 + 自动快照存在
        let result = try await store.restoreBackup(from: backupURL)
        XCTAssertEqual(result.vocabCount, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.autoBackupURL.path))

        let restored = try await store.fetchVocab(filter: .all)
        let lemmas = Set(restored.map(\.lemma))
        XCTAssertEqual(lemmas, ["resilient", "pragmatic"])
    }

    func testRestoreRejectsCorruptOrInvalidBackup() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbPath = dir.appendingPathComponent("user_data.sqlite").path
        let store = try UserStore(path: dbPath)
        _ = try await store.collect(CollectRequest(word: "anchor", lemma: "anchor"))

        // 垃圾文本文件
        let corruptURL = dir.appendingPathComponent("corrupt.sqlite")
        try Data("not a sqlite database".utf8).write(to: corruptURL)
        do {
            _ = try await store.restoreBackup(from: corruptURL)
            XCTFail("Expected corrupt backup to throw")
        } catch {
            // expected
        }

        // 合法 SQLite 但缺少 vocab_items 表
        let emptySQLiteURL = dir.appendingPathComponent("empty.sqlite")
        let emptyConn = try SQLiteConnection(path: emptySQLiteURL.path)
        try emptyConn.execute("CREATE TABLE dummy (id INTEGER PRIMARY KEY)")
        do {
            _ = try await store.restoreBackup(from: emptySQLiteURL)
            XCTFail("Expected invalid schema backup to throw")
        } catch {
            // expected
        }

        // 原库数据完好无损
        let items = try await store.fetchVocab(filter: .all)
        XCTAssertEqual(items.map(\.lemma), ["anchor"])
    }

    func testKokoroDefaultDirectoryUsesLexiFlowPathWhenNoLegacy() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = ModelAssetManager.defaultDirectory().path
        XCTAssertTrue(
            path.contains("LexiFlow/Models/Kokoro-v1.0") || path.contains("Nexus/Assets/Kokoro-v1.0"),
            "Unexpected Kokoro model directory: \(path)"
        )
    }

    func testDictionaryLookupPerformanceBaseline() async throws {
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let dbURL = cwd.appendingPathComponent("Resources/dictionary.sqlite")
        guard FileManager.default.fileExists(atPath: dbURL.path) else {
            throw XCTSkip("Resources/dictionary.sqlite not found in current working directory")
        }

        let store = try DictionaryStore(path: dbURL.path)
        let sampleWords = [
            "reputation", "efficient", "pragmatic", "resilient", "abandon",
            "curriculum", "analysis", "architecture", "benchmark", "cognitive",
            "collocation", "consistent", "context", "database", "dictionary",
            "eloquent", "ephemeral", "framework", "generate", "hierarchy",
            "implement", "integrity", "interface", "knowledge", "language",
            "latency", "memory", "migration", "network", "optimize"
        ]

        var coldSamplesMs: [Double] = []
        for word in sampleWords {
            let start = CFAbsoluteTimeGetCurrent()
            _ = try await store.lookup(word)
            coldSamplesMs.append((CFAbsoluteTimeGetCurrent() - start) * 1000.0)
        }

        var warmSamplesMs: [Double] = []
        for word in sampleWords {
            let start = CFAbsoluteTimeGetCurrent()
            _ = try await store.lookup(word)
            warmSamplesMs.append((CFAbsoluteTimeGetCurrent() - start) * 1000.0)
        }

        coldSamplesMs.sort()
        warmSamplesMs.sort()
        let p95Index = min(coldSamplesMs.count - 1, Int(Double(coldSamplesMs.count) * 0.95))
        let coldP95 = coldSamplesMs[p95Index]
        let warmP95 = warmSamplesMs[p95Index]

        print(String(format: "[Perf] Dictionary lookup (n=%d): cold P95=%.2fms, warm P95=%.2fms",
                     sampleWords.count, coldP95, warmP95))
        XCTAssertLessThan(coldP95, 100.0, "Cold lookup P95 exceeded 100ms: \(coldP95)ms")
        XCTAssertLessThan(warmP95, 15.0, "Warm lookup P95 exceeded 15ms: \(warmP95)ms")
    }

    func testWordVisualAutoRoutingConcreteVsAbstract() {
        let src = DictionarySourceInfo(packID: "test", name: "test", license: "MIT", attribution: "test", version: "1")
        let concreteEntry = WordEntry(
            id: "1", word: "volcano", normalizedWord: "volcano", language: "en",
            definitionZH: "n. 火山",
            source: src,
            relations: [WordRelation(type: .hypernym, word: "natural_object")]
        )
        let concreteRoute = WordVisualService.route(for: concreteEntry, emojiGlyph: "🌋", hasRoots: false)
        XCTAssertTrue(concreteRoute.isConcrete)
        XCTAssertEqual(concreteRoute.defaultMode, WordVisualMode.icon)

        let abstractEntry = WordEntry(
            id: "2", word: "efficient", normalizedWord: "efficient", language: "en",
            definitionZH: "adj. 高效的",
            source: src,
            relations: [WordRelation(type: .antonym, word: "inefficient")]
        )
        let abstractRoute = WordVisualService.route(for: abstractEntry, emojiGlyph: nil, hasRoots: true)
        XCTAssertFalse(abstractRoute.isConcrete)
        XCTAssertEqual(abstractRoute.defaultMode, WordVisualMode.autoDiagram)
        XCTAssertEqual(abstractRoute.diagramKind, WordDiagramKind.spectrum)
        XCTAssertEqual(abstractRoute.leftAntonym, "inefficient")
    }

    func testSentenceCollocationMatching() async throws {
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let dbURL = cwd.appendingPathComponent("Resources/dictionary.sqlite")
        guard FileManager.default.fileExists(atPath: dbURL.path) else {
            throw XCTSkip("Resources/dictionary.sqlite not found")
        }
        let store = try DictionaryStore(path: dbURL.path)
        let matched = await store.matchCollocations(in: "We must maintain one's reputation and have a reputation for quality.")
        XCTAssertFalse(matched.isEmpty, "Expected sentence collocation matcher to detect reputation collocations")
    }

    func testLicenseAntiTamperExpiryAndMachineBinding() throws {
        let pair = LicenseVerifier.generateTestKeyPair()
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        // 1. 正常签发与验签
        let validPayload = LicensePayload(
            product: "mac", email: "pro@lexiflow.app", variant: "pro",
            issuedAt: Int(now.timeIntervalSince1970),
            expiresAt: Int(now.timeIntervalSince1970) + 86400,
            machineHash: "abcdef0123456789"
        )
        let key = try LicenseVerifier.sign(payload: validPayload, privateKeyRawBase64: pair.privateKeyRawBase64)
        let verified = try LicenseVerifier.verify(
            key: key,
            publicKeyBase64: pair.publicKeyBase64,
            now: now,
            machineHashProvider: { "abcdef0123456789" }
        )
        XCTAssertEqual(verified.email, "pro@lexiflow.app")

        // 2. 篡改任意字符 -> invalidSignature
        let parts = key.split(separator: ".")
        let tampered = String(parts[0].dropLast()) + (parts[0].last == "A" ? "B" : "A") + "." + parts[1]
        XCTAssertThrowsError(try LicenseVerifier.verify(
            key: tampered,
            publicKeyBase64: pair.publicKeyBase64,
            now: now,
            machineHashProvider: { "abcdef0123456789" }
        ))

        // 3. 过期拦截 -> expired
        XCTAssertThrowsError(try LicenseVerifier.verify(
            key: key,
            publicKeyBase64: pair.publicKeyBase64,
            now: now.addingTimeInterval(86400 * 2),
            machineHashProvider: { "abcdef0123456789" }
        )) { error in
            XCTAssertEqual(error as? LicenseVerifier.VerifyError, .expired)
        }

        // 4. 异机拦截 -> machineMismatch
        XCTAssertThrowsError(try LicenseVerifier.verify(
            key: key,
            publicKeyBase64: pair.publicKeyBase64,
            now: now,
            machineHashProvider: { "0000000000000000" }
        )) { error in
            XCTAssertEqual(error as? LicenseVerifier.VerifyError, .machineMismatch)
        }
    }

    func testGoogleFreeTranslationResponseParsing() throws {
        let sampleJSON = """
        [
          [["An efficient solution ", "一个高效的解决方案", null, null, 10], ["for everyone.", "面向所有人。", null, null, 10]],
          [["noun", ["solution", "answer", "resolution"]]],
          "zh-CN"
        ]
        """
        let result = try GoogleFreeTranslationClient.parseResponse(
            data: Data(sampleJSON.utf8),
            source: "zh-Hans",
            target: "en"
        )
        XCTAssertEqual(result.engineID, "google-free")
        XCTAssertEqual(result.text, "An efficient solution for everyone.")
        XCTAssertEqual(result.alternatives, ["noun: solution、answer、resolution"])
    }

    func testGoogleFreeTranslationLiveEmerge() async throws {
        let result = try await GoogleFreeTranslationClient.translate(text: "emerge", source: "en", target: "zh-Hans")
        print("[LiveGoogle] engine=\(result.engineID), text=\(result.text), alts=\(result.alternatives.count), defs=\(result.googleDefinitions.count), syns=\(result.googleSynonyms.count), exs=\(result.googleExamples.count)")
        XCTAssertEqual(result.engineID, "google-free")
        XCTAssertFalse(result.text.isEmpty)
    }

    func testBaiduTranslationResponseParsingAndMD5() throws {
        XCTAssertEqual(BaiduTranslationClient.md5Hex("2015063000000001apple143566028812345678"), "f89f9594663708c1605f3d736d01d2d4")
        let okJSON = """
        {"from":"en","to":"zh","trans_result":[{"src":"emerge","dst":"出现"}]}
        """
        let res = try BaiduTranslationClient.parseResponse(data: Data(okJSON.utf8), source: "en", target: "zh-Hans")
        XCTAssertEqual(res.engineID, "baidu")
        XCTAssertEqual(res.text, "出现")

        let errJSON = """
        {"error_code":"54001","error_msg":"Invalid Sign"}
        """
        XCTAssertThrowsError(try BaiduTranslationClient.parseResponse(data: Data(errJSON.utf8), source: "en", target: "zh-Hans"))
    }

    func testOnlineDictionaryAggregatorLiveAndCache() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let aggregator = OnlineDictionaryAggregator(baseDirectory: dir)
        let detail = try await aggregator.lookup(word: "emerge", forceRefresh: true)
        print("[Aggregated] sources=\(detail.activeSources), zh=\(detail.zhDefinitions.count), en=\(detail.enDefinitions.count), col=\(detail.collocations.count), ex=\(detail.examples.count), syn=\(detail.synonyms.count), cog=\(detail.cognates.count)")
        XCTAssertFalse(detail.activeSources.isEmpty)
        XCTAssertFalse(detail.isEmpty)
        // 验证本地缓存命中
        let cached = await aggregator.cached(for: "emerge")
        XCTAssertEqual(cached?.word, "emerge")
    }

    func testYoudaoChineseJSONParsing() throws {
        let sample = """
        {
          "ce": {
            "word": [{
              "phone": "fàn wéi",
              "trs": [
                {"tr": [{"l": {"pos": "n.", "i": ["", {"#text": "scope"}], "#tran": "范围，领域；视野；界限"}}]},
                {"tr": [{"l": {"pos": "n.", "i": ["", {"#text": "range"}], "#tran": "范围，界限；一系列"}}]}
              ]
            }]
          },
          "web_trans": {
            "web-translation": [
              {"@same": "true", "key": "范围", "trans": [{"value": "Scope"}, {"value": "extent"}, {"value": "limits"}]}
            ]
          }
        }
        """
        let parsed = OnlineDictionaryAggregator.parseYoudaoChineseJSON(Data(sample.utf8), query: "范围")
        XCTAssertEqual(parsed?.pinyin, "fàn wéi")
        XCTAssertEqual(parsed?.entries.count, 2)
        XCTAssertEqual(parsed?.entries.first?.word, "scope")
        XCTAssertEqual(parsed?.entries.first?.pos, "n.")
        XCTAssertEqual(parsed?.webTranslations, ["extent", "limits"])
    }

    func testLanguageToolParsingAndRevisionEngineApply() throws {
        let text = "She don't have many informations."
        let sample = """
        {
          "matches": [
            {
              "message": "The verb 'don't' does not agree with 'She'.",
              "shortMessage": "Grammar",
              "offset": 4,
              "length": 5,
              "replacements": [{"value": "doesn't"}],
              "rule": {"id": "HE_VERB_AGR", "issueType": "grammar", "category": {"id": "GRAMMAR"}}
            },
            {
              "message": "'information' is an uncountable noun.",
              "shortMessage": "Uncountable noun",
              "offset": 20,
              "length": 12,
              "replacements": [{"value": "information"}],
              "rule": {"id": "UNCOUNTABLE_NOUN", "issueType": "misspelling", "category": {"id": "TYPOS"}}
            }
          ]
        }
        """
        let issues = try LanguageToolClient.parseResponse(Data(sample.utf8), originalText: text)
        XCTAssertEqual(issues.count, 2)
        XCTAssertEqual(issues[0].originalText, "don't")
        XCTAssertEqual(issues[0].category, .grammar)
        XCTAssertEqual(issues[1].originalText, "informations")
        XCTAssertEqual(issues[1].category, .spelling)

        let single = RevisionEngine.apply(issue: issues[0], replacement: "doesn't", to: text)
        XCTAssertEqual(single, "She doesn't have many informations.")

        let all = RevisionEngine.applyAll(issues: issues, to: text)
        XCTAssertEqual(all, "She doesn't have many information.")
    }

    func testHarperLocalOfflineLintAndMerge() {
        let text = "This is an test sentence with a error."
        let start = CFAbsoluteTimeGetCurrent()
        let res = HarperLocalClient.check(text: text, language: "en-US")
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        print(String(format: "[Harper] Offline lint found %d issues in %.2fms", res.issues.count, elapsedMs))
        XCTAssertEqual(res.activeSources, [.harperLocal])
        XCTAssertGreaterThanOrEqual(res.issues.count, 1)
        XCTAssertTrue(res.issues.allSatisfy { $0.source == .harperLocal })

        // 验证 "i am happy last year" 离线识别大小写 + 过去时态一致
        let tenseText = "i am happy last year"
        let tenseRes = HarperLocalClient.check(text: tenseText, language: "en-US")
        let fixed = RevisionEngine.applyAll(issues: tenseRes.issues, to: tenseText)
        XCTAssertEqual(fixed, "I was happy last year")
    }
}
