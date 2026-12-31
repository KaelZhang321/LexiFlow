import Foundation
import CryptoKit

/// 聚合在线词典结果（FreeDict + Datamuse + Google + 有道 + Bing 去重合并）。
public struct AggregatedWordDetail: Codable, Sendable, Equatable {
    public struct SenseItem: Codable, Sendable, Equatable, Hashable {
        public var pos: String
        public var text: String
        public var source: String

        public init(pos: String, text: String, source: String) {
            self.pos = pos
            self.text = text
            self.source = source
        }
    }

    public struct CollocationItem: Codable, Sendable, Equatable, Hashable {
        public var phrase: String
        public var translation: String
        public var source: String

        public init(phrase: String, translation: String, source: String) {
            self.phrase = phrase
            self.translation = translation
            self.source = source
        }
    }

    public struct ExampleItem: Codable, Sendable, Equatable, Hashable {
        public var en: String
        public var zh: String
        public var source: String

        public init(en: String, zh: String, source: String) {
            self.en = en
            self.zh = zh
            self.source = source
        }
    }

    public struct CognateItem: Codable, Sendable, Equatable, Hashable {
        public var pos: String
        public var word: String
        public var translation: String
        public var source: String

        public init(pos: String, word: String, translation: String, source: String) {
            self.pos = pos
            self.word = word
            self.translation = translation
            self.source = source
        }
    }

    public var word: String
    public var phoneticUS: String?
    public var phoneticUK: String?
    public var audioURL: String?
    public var primaryTranslationZH: String?
    public var zhDefinitions: [SenseItem]
    public var enDefinitions: [SenseItem]
    public var collocations: [CollocationItem]
    public var examples: [ExampleItem]
    public var synonyms: [String]
    public var antonyms: [String]
    public var cognates: [CognateItem]
    public var activeSources: [String]
    public var fetchedAt: Date

    public init(word: String,
                phoneticUS: String? = nil,
                phoneticUK: String? = nil,
                audioURL: String? = nil,
                primaryTranslationZH: String? = nil,
                zhDefinitions: [SenseItem] = [],
                enDefinitions: [SenseItem] = [],
                collocations: [CollocationItem] = [],
                examples: [ExampleItem] = [],
                synonyms: [String] = [],
                antonyms: [String] = [],
                cognates: [CognateItem] = [],
                activeSources: [String] = [],
                fetchedAt: Date = Date()) {
        self.word = word
        self.phoneticUS = phoneticUS
        self.phoneticUK = phoneticUK
        self.audioURL = audioURL
        self.primaryTranslationZH = primaryTranslationZH
        self.zhDefinitions = zhDefinitions
        self.enDefinitions = enDefinitions
        self.collocations = collocations
        self.examples = examples
        self.synonyms = synonyms
        self.antonyms = antonyms
        self.cognates = cognates
        self.activeSources = activeSources
        self.fetchedAt = fetchedAt
    }

    public var isEmpty: Bool {
        (primaryTranslationZH ?? "").isEmpty && zhDefinitions.isEmpty && enDefinitions.isEmpty
    }
}

/// 有道中译英结果（含拼音 + 多条英文释义 + 网络释义）。
public struct YoudaoChineseDetail: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable, Hashable {
        public var pos: String
        public var word: String
        public var gloss: String

        public init(pos: String, word: String, gloss: String) {
            self.pos = pos
            self.word = word
            self.gloss = gloss
        }
    }

    public var query: String
    public var pinyin: String?
    public var entries: [Entry]
    public var webTranslations: [String]

    public init(query: String, pinyin: String? = nil, entries: [Entry] = [], webTranslations: [String] = []) {
        self.query = query
        self.pinyin = pinyin
        self.entries = entries
        self.webTranslations = webTranslations
    }

    public var isEmpty: Bool {
        entries.isEmpty && webTranslations.isEmpty && (pinyin ?? "").isEmpty
    }
}

/// 并行聚合 Free Dictionary + Datamuse + Google + 有道 + Bing，自动去重并本地持久化缓存。
public actor OnlineDictionaryAggregator {
    public static let shared = OnlineDictionaryAggregator()

    private let cacheDirectory: URL
    private var memoryCache: [String: AggregatedWordDetail] = [:]
    private var youdaoWordCache: [String: AggregatedWordDetail] = [:]
    private var youdaoChineseCache: [String: YoudaoChineseDetail] = [:]
    private let maxMemoryCacheEntries = 200
    private let sharedSession: URLSession

    public init(baseDirectory: URL? = nil) {
        let fm = FileManager.default
        let support = baseDirectory ?? (fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory)
            .appendingPathComponent("LexiFlow", isDirectory: true)
        self.cacheDirectory = support.appendingPathComponent("OnlineDictCache", isDirectory: true)
        try? fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 7
        config.timeoutIntervalForResource = 10
        config.httpMaximumConnectionsPerHost = 4
        if let proxyDict = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [AnyHashable: Any] {
            config.connectionProxyDictionary = proxyDict
        }
        self.sharedSession = URLSession(configuration: config)
    }

    private func cacheURL(for word: String) -> URL {
        let digest = SHA256.hash(data: Data(word.lowercased().utf8))
        let key = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent("\(key).json")
    }

    public func cached(for word: String) -> AggregatedWordDetail? {
        let key = word.lowercased()
        if let mem = memoryCache[key] {
            return mem
        }
        let url = cacheURL(for: word)
        guard let data = try? Data(contentsOf: url),
              let item = try? JSONDecoder().decode(AggregatedWordDetail.self, from: data) else {
            return nil
        }
        memoryCache[key] = item
        return item
    }

    private func saveCache(_ detail: AggregatedWordDetail) {
        guard !detail.isEmpty else { return }
        if memoryCache.count >= maxMemoryCacheEntries {
            memoryCache.removeAll(keepingCapacity: true)
        }
        memoryCache[detail.word.lowercased()] = detail
        let url = cacheURL(for: detail.word)
        if let data = try? JSONEncoder().encode(detail) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// 并行拉取 5 个免费词典源并去重合并；若全部失败则返回缓存（若有）或抛错。
    public func lookup(word rawWord: String, forceRefresh: Bool = false) async throws -> AggregatedWordDetail {
        let word = rawWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else {
            throw LexiError.entryNotFound("查询词为空")
        }
        if !forceRefresh, let hit = cached(for: word) {
            return hit
        }

        let session = sharedSession

        async let freeDictTask = Self.fetchFreeDict(word: word, session: session)
        async let datamuseTask = Self.fetchDatamuse(word: word, session: session)
        async let googleTask = Self.fetchGoogle(word: word)
        async let youdaoTask = Self.fetchYoudao(word: word, session: session)
        async let bingTask = Self.fetchBing(word: word, session: session)

        let freeDict = await freeDictTask
        let datamuse = await datamuseTask
        let google = await googleTask
        let youdao = await youdaoTask
        let bing = await bingTask

        let merged = Self.merge(
            word: word,
            freeDict: freeDict,
            datamuse: datamuse,
            google: google,
            youdao: youdao,
            bing: bing
        )
        if merged.isEmpty {
            if let hit = cached(for: word) { return hit }
            throw LexiError.translationFailed(reason: "在线词典接口暂不可用，请检查网络或切换至本机离线词典")
        }
        saveCache(merged)
        return merged
    }

    // MARK: - 合并去重

    private struct SourceChunk: Sendable {
        var sourceName: String
        var phoneticUS: String?
        var phoneticUK: String?
        var audioURL: String?
        var primaryZH: String?
        var zhDefs: [AggregatedWordDetail.SenseItem] = []
        var enDefs: [AggregatedWordDetail.SenseItem] = []
        var collocations: [AggregatedWordDetail.CollocationItem] = []
        var examples: [AggregatedWordDetail.ExampleItem] = []
        var synonyms: [String] = []
        var antonyms: [String] = []
        var cognates: [AggregatedWordDetail.CognateItem] = []
    }

    private static func merge(word: String,
                              freeDict: SourceChunk?,
                              datamuse: SourceChunk?,
                              google: SourceChunk?,
                              youdao: SourceChunk?,
                              bing: SourceChunk?) -> AggregatedWordDetail {
        let chunks = [youdao, google, freeDict, datamuse, bing].compactMap { $0 }
        var detail = AggregatedWordDetail(word: word)
        var seenZH = Set<String>()
        var seenEN = Set<String>()
        var seenColloc = Set<String>()
        var seenEx = Set<String>()
        var seenSyn = Set<String>()
        var seenAnt = Set<String>()
        var seenCog = Set<String>()

        for chunk in chunks {
            var contributed = false
            if detail.phoneticUS == nil, let p = chunk.phoneticUS, !p.isEmpty { detail.phoneticUS = p; contributed = true }
            if detail.phoneticUK == nil, let p = chunk.phoneticUK, !p.isEmpty { detail.phoneticUK = p; contributed = true }
            if detail.audioURL == nil, let a = chunk.audioURL, !a.isEmpty { detail.audioURL = a; contributed = true }
            if detail.primaryTranslationZH == nil, let z = chunk.primaryZH, !z.isEmpty { detail.primaryTranslationZH = z; contributed = true }

            for item in chunk.zhDefs {
                let key = "\(item.pos.lowercased())|\(item.text.lowercased())"
                if seenZH.insert(key).inserted {
                    detail.zhDefinitions.append(item)
                    contributed = true
                }
            }
            for item in chunk.enDefs {
                let key = item.text.lowercased().trimmingCharacters(in: .punctuationCharacters)
                if !key.isEmpty, seenEN.insert(key).inserted {
                    detail.enDefinitions.append(item)
                    contributed = true
                }
            }
            for item in chunk.collocations {
                let key = item.phrase.lowercased()
                if !key.isEmpty, seenColloc.insert(key).inserted {
                    detail.collocations.append(item)
                    contributed = true
                }
            }
            for item in chunk.examples {
                let key = item.en.lowercased().prefix(60)
                if !key.isEmpty, seenEx.insert(String(key)).inserted {
                    detail.examples.append(item)
                    contributed = true
                }
            }
            for s in chunk.synonyms {
                let k = s.lowercased()
                if !k.isEmpty, k != word.lowercased(), seenSyn.insert(k).inserted {
                    detail.synonyms.append(s)
                    contributed = true
                }
            }
            for a in chunk.antonyms {
                let k = a.lowercased()
                if !k.isEmpty, k != word.lowercased(), seenAnt.insert(k).inserted {
                    detail.antonyms.append(a)
                    contributed = true
                }
            }
            for c in chunk.cognates {
                let k = c.word.lowercased()
                if !k.isEmpty, seenCog.insert(k).inserted {
                    detail.cognates.append(c)
                    contributed = true
                }
            }
            if contributed, !detail.activeSources.contains(chunk.sourceName) {
                detail.activeSources.append(chunk.sourceName)
            }
        }
        detail.enDefinitions = Array(detail.enDefinitions.prefix(8))
        detail.collocations = Array(detail.collocations.prefix(16))
        detail.examples = Array(detail.examples.prefix(10))
        detail.synonyms = Array(detail.synonyms.prefix(16))
        detail.antonyms = Array(detail.antonyms.prefix(10))
        detail.cognates = Array(detail.cognates.prefix(12))
        return detail
    }

    // MARK: - 1. Free Dictionary API

    private static func fetchFreeDict(word: String, session: URLSession) async -> SourceChunk? {
        guard let encoded = word.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.dictionaryapi.dev/api/v2/entries/en/\(encoded)") else { return nil }
        guard let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let first = arr.first else { return nil }

        var chunk = SourceChunk(sourceName: "FreeDict")
        if let phonetics = first["phonetics"] as? [[String: Any]] {
            for p in phonetics {
                let text = (p["text"] as? String)?.replacingOccurrences(of: "/", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                let audio = p["audio"] as? String
                if let audio, !audio.isEmpty, chunk.audioURL == nil {
                    chunk.audioURL = audio
                }
                if let text, !text.isEmpty {
                    if let audio, audio.contains("-uk") {
                        chunk.phoneticUK = chunk.phoneticUK ?? text
                    } else {
                        chunk.phoneticUS = chunk.phoneticUS ?? text
                    }
                }
            }
        }
        if let meanings = first["meanings"] as? [[String: Any]] {
            for m in meanings {
                let pos = (m["partOfSpeech"] as? String) ?? ""
                if let syns = m["synonyms"] as? [String] { chunk.synonyms.append(contentsOf: syns.prefix(6)) }
                if let ants = m["antonyms"] as? [String] { chunk.antonyms.append(contentsOf: ants.prefix(6)) }
                if let defs = m["definitions"] as? [[String: Any]] {
                    for d in defs.prefix(3) {
                        if let defText = d["definition"] as? String, !defText.isEmpty {
                            chunk.enDefs.append(.init(pos: pos, text: defText, source: "FreeDict"))
                        }
                        if let ex = d["example"] as? String, !ex.isEmpty {
                            chunk.examples.append(.init(en: ex, zh: "", source: "FreeDict"))
                        }
                    }
                }
            }
        }
        return chunk
    }

    // MARK: - 2. Datamuse API（高频搭配与强关联词）

    private static func fetchDatamuse(word: String, session: URLSession) async -> SourceChunk? {
        guard let q = word.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api.datamuse.com/words?rel_jjb=\(q)&max=8") else { return nil }
        guard let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }

        var chunk = SourceChunk(sourceName: "Datamuse")
        for item in arr {
            if let adj = item["word"] as? String, !adj.isEmpty {
                chunk.collocations.append(.init(phrase: "\(adj) \(word)", translation: "", source: "Datamuse"))
            }
        }
        return chunk.collocations.isEmpty ? nil : chunk
    }

    // MARK: - 3. Google 免费翻译

    private static func fetchGoogle(word: String) async -> SourceChunk? {
        guard let res = try? await GoogleFreeTranslationClient.translate(text: word, source: "en", target: "zh-Hans") else {
            return nil
        }
        var chunk = SourceChunk(sourceName: "Google")
        chunk.primaryZH = res.text
        chunk.phoneticUS = res.phonetic
        for alt in res.alternatives {
            let parts = alt.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 {
                chunk.zhDefs.append(.init(pos: parts[0], text: parts[1], source: "Google"))
            } else {
                chunk.zhDefs.append(.init(pos: "", text: alt, source: "Google"))
            }
        }
        for def in res.googleDefinitions {
            chunk.enDefs.append(.init(pos: "", text: def, source: "Google"))
        }
        chunk.synonyms = res.googleSynonyms
        for ex in res.googleExamples {
            chunk.examples.append(.init(en: ex, zh: "", source: "Google"))
        }
        return chunk
    }

    // MARK: - 4. 有道词典公开 JSON API（双语释义 + 短语搭配 + 双语例句 + 同根词）

    private static func fetchYoudao(word: String, session: URLSession) async -> SourceChunk? {
        guard let q = word.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://dict.youdao.com/jsonapi?q=\(q)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        var chunk = SourceChunk(sourceName: "有道")
        if let ec = root["ec"] as? [String: Any],
           let words = ec["word"] as? [[String: Any]],
           let first = words.first {
            chunk.phoneticUS = first["usphone"] as? String
            chunk.phoneticUK = first["ukphone"] as? String
            if let trs = first["trs"] as? [[String: Any]] {
                for tr in trs {
                    if let inner = tr["tr"] as? [[String: Any]],
                       let l = inner.first?["l"] as? [String: Any],
                       let iArr = l["i"] as? [String],
                       let text = iArr.first, !text.isEmpty {
                        if chunk.primaryZH == nil { chunk.primaryZH = text }
                        chunk.zhDefs.append(.init(pos: "", text: text, source: "有道"))
                    }
                }
            }
        }
        if let phrs = root["phrs"] as? [String: Any],
           let list = phrs["phrs"] as? [[String: Any]] {
            for item in list.prefix(6) {
                guard let phr = item["phr"] as? [String: Any],
                      let head = (phr["headword"] as? [String: Any])?["l"] as? [String: Any],
                      let phrase = head["i"] as? String, !phrase.isEmpty else { continue }
                var trans = ""
                if let trs = phr["trs"] as? [[String: Any]],
                   let tr = trs.first?["tr"] as? [String: Any],
                   let l = tr["l"] as? [String: Any],
                   let i = l["i"] as? String {
                    trans = i
                }
                chunk.collocations.append(.init(phrase: phrase, translation: trans, source: "有道"))
            }
        }
        if let blng = root["blng_sents_part"] as? [String: Any],
           let pairs = blng["sentence-pair"] as? [[String: Any]] {
            for p in pairs.prefix(4) {
                let en = (p["sentence"] as? String) ?? ""
                let zh = (p["sentence-translation"] as? String) ?? ""
                if !en.isEmpty {
                    chunk.examples.append(.init(en: en, zh: zh, source: "有道"))
                }
            }
        }
        if let relWord = root["rel_word"] as? [String: Any],
           let rels = relWord["rels"] as? [[String: Any]] {
            for r in rels {
                guard let rel = r["rel"] as? [String: Any],
                      let pos = rel["pos"] as? String,
                      let words = rel["words"] as? [[String: Any]] else { continue }
                for w in words {
                    let wd = (w["word"] as? String) ?? ""
                    let tran = (w["tran"] as? String) ?? ""
                    if !wd.isEmpty {
                        chunk.cognates.append(.init(pos: pos, word: wd, translation: tran, source: "有道"))
                    }
                }
            }
        }
        return chunk.zhDefs.isEmpty && chunk.collocations.isEmpty && chunk.examples.isEmpty ? nil : chunk
    }

    /// 划词弹窗专用：快速查询有道英译中（带内存缓存，不等待其它 4 个源）。
    public func lookupYoudaoEnglish(word: String) async -> AggregatedWordDetail? {
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        if let cached = youdaoWordCache[key] { return cached }
        if let agg = memoryCache[key], agg.activeSources.contains("有道") {
            let ydDefs = agg.zhDefinitions.filter { $0.source == "有道" }
            if !ydDefs.isEmpty {
                let detail = AggregatedWordDetail(
                    word: key,
                    phoneticUS: agg.phoneticUS,
                    phoneticUK: agg.phoneticUK,
                    primaryTranslationZH: ydDefs.first?.text ?? agg.primaryTranslationZH,
                    zhDefinitions: ydDefs,
                    activeSources: ["有道"]
                )
                youdaoWordCache[key] = detail
                return detail
            }
        }
        guard let chunk = await Self.fetchYoudao(word: key, session: sharedSession) else { return nil }
        let detail = AggregatedWordDetail(
            word: key,
            phoneticUS: chunk.phoneticUS,
            phoneticUK: chunk.phoneticUK,
            primaryTranslationZH: chunk.primaryZH,
            zhDefinitions: chunk.zhDefs,
            collocations: chunk.collocations,
            examples: chunk.examples,
            cognates: chunk.cognates,
            activeSources: ["有道"]
        )
        if youdaoWordCache.count >= maxMemoryCacheEntries {
            youdaoWordCache.removeAll(keepingCapacity: true)
        }
        youdaoWordCache[key] = detail
        return detail
    }

    /// 划词弹窗专用：查询有道中译英（返回拼音 + 多条英文词义 + 网络释义）。
    public func lookupYoudaoChinese(query: String) async -> YoudaoChineseDetail? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let cached = youdaoChineseCache[trimmed] { return cached }
        guard let q = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://dict.youdao.com/jsonapi?q=\(q)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await sharedSession.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let parsed = Self.parseYoudaoChineseJSON(data, query: trimmed) else { return nil }
        if youdaoChineseCache.count >= maxMemoryCacheEntries {
            youdaoChineseCache.removeAll(keepingCapacity: true)
        }
        youdaoChineseCache[trimmed] = parsed
        return parsed
    }

    /// 解析有道 jsonapi 的中译英 JSON（纯函数，便于单元测试）。
    public static func parseYoudaoChineseJSON(_ data: Data, query: String) -> YoudaoChineseDetail? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var pinyin: String?
        var entries: [YoudaoChineseDetail.Entry] = []
        var seenWords = Set<String>()

        if let ce = root["ce"] as? [String: Any],
           let words = ce["word"] as? [[String: Any]],
           let first = words.first {
            if let phone = first["phone"] as? String, !phone.isEmpty {
                pinyin = phone
            }
            if let trs = first["trs"] as? [[String: Any]] {
                for tr in trs {
                    guard let inner = tr["tr"] as? [[String: Any]],
                          let l = inner.first?["l"] as? [String: Any] else { continue }
                    let pos = (l["pos"] as? String) ?? ""
                    var engWord = ""
                    if let iArr = l["i"] as? [Any] {
                        for elem in iArr {
                            if let dict = elem as? [String: Any], let txt = dict["#text"] as? String, !txt.trimmingCharacters(in: .whitespaces).isEmpty {
                                engWord = txt.trimmingCharacters(in: .whitespaces)
                                break
                            } else if let str = elem as? String, !str.trimmingCharacters(in: .whitespaces).isEmpty {
                                engWord = str.trimmingCharacters(in: .whitespaces)
                                break
                            }
                        }
                    }
                    guard !engWord.isEmpty else { continue }
                    let key = engWord.lowercased()
                    guard !seenWords.contains(key) else { continue }
                    seenWords.insert(key)

                    var gloss = ""
                    if let rawTran = l["#tran"] as? String, !rawTran.isEmpty {
                        let parts = rawTran.split(whereSeparator: { $0 == "；" || $0 == ";" }).prefix(2)
                        gloss = parts.joined(separator: "；").trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    entries.append(.init(pos: pos, word: engWord, gloss: gloss))
                }
            }
        }

        if pinyin == nil,
           let simple = root["simple"] as? [String: Any],
           let words = simple["word"] as? [[String: Any]],
           let phone = words.first?["phone"] as? String, !phone.isEmpty {
            pinyin = phone
        }

        var webTrans: [String] = []
        if let web = root["web_trans"] as? [String: Any],
           let list = web["web-translation"] as? [[String: Any]] {
            let exact = list.first { ($0["@same"] as? String) == "true" || ($0["key"] as? String) == query }
            if let transArr = exact?["trans"] as? [[String: Any]] {
                for item in transArr {
                    guard let val = item["value"] as? String else { continue }
                    let cleaned = val.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cleaned.isEmpty else { continue }
                    let key = cleaned.lowercased()
                    guard !seenWords.contains(key) else { continue }
                    seenWords.insert(key)
                    webTrans.append(cleaned)
                    if webTrans.count >= 6 { break }
                }
            }
        }

        let detail = YoudaoChineseDetail(
            query: query,
            pinyin: pinyin,
            entries: Array(entries.prefix(6)),
            webTranslations: webTrans
        )
        return detail.isEmpty ? nil : detail
    }

    // MARK: - 5. Bing 词典建议接口

    private static func fetchBing(word: String, session: URLSession) async -> SourceChunk? {
        guard let q = word.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api.bing.com/qsonhs.aspx?type=cb&q=\(q)") else { return nil }
        guard let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let asObj = root["AS"] as? [String: Any],
              let results = asObj["Results"] as? [[String: Any]] else { return nil }

        var chunk = SourceChunk(sourceName: "Bing")
        for r in results {
            guard let suggests = r["Suggests"] as? [[String: Any]] else { continue }
            for s in suggests.prefix(4) {
                if let txt = s["Txt"] as? String, txt.lowercased() != word.lowercased(), txt.contains(" ") {
                    chunk.collocations.append(.init(phrase: txt, translation: "", source: "Bing"))
                }
            }
        }
        return chunk.collocations.isEmpty ? nil : chunk
    }
}
