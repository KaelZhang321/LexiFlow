import Foundation
import SwiftUI
import AppKit
import LexiFlowCore

extension LanguagePair {
    static func detect(for text: String) -> LanguagePair {
        let hasCJK = text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value) ||
            (0x3400...0x4DBF).contains(scalar.value) ||
            (0xF900...0xFAFF).contains(scalar.value)
        }
        return hasCJK ? .zhToEn : .enToZh
    }
}

@MainActor
final class PanelViewModel: ObservableObject {
    @Published var query = ""
    @Published var isManual = false
    @Published var isLoading = false
    @Published var wordEntry: WordEntry?
    @Published var systemGroups: [DefinitionGroup] = []
    @Published var resolution: LemmaResolution?
    @Published var lookupCount = 0
    @Published var isCollected = false
    @Published var contextSentence: String?
    @Published var translation: String?
    @Published var translationPair: LanguagePair = .enToZh
    @Published var cleaned: CleanedText?
    @Published var errorMessage: String?
    @Published var statusMessage: String?
    @Published var sourceLabel: String?
    @Published var isTranslating = false
    @Published var isSentenceMode = false
    @Published var isCollecting = false
    @Published var isPinned = false
    @Published var lastCollectedIsNew = false
    @Published var manualFocusToken = 0
    @Published var isAddingContext = false
    @Published var contextDraft = ""
    @Published var youdaoWordDetail: AggregatedWordDetail?
    @Published var youdaoChineseDetail: YoudaoChineseDetail?
    @Published var zhExtraEntries: [YoudaoChineseDetail.Entry] = []
    @Published var isRevisionMode = false
    @Published var revisionResult: RevisionResult?
    @Published var isCheckingRevision = false
    @Published var sentenceRevisionIssues: [RevisionIssue] = []
    @Published var measuredContentHeight: CGFloat = 0

    private unowned let appModel: AppModel
    private var currentSource: CaptureResult?
    private var targetApplication: NSRunningApplication?
    private var lastCollectedVocabID: String?
    private var generation = 0

    init(appModel: AppModel) {
        self.appModel = appModel
    }

    var doubleClickLookupEnabled: Bool {
        appModel.prefs.doubleClickLookupEnabled
    }

    func setDoubleClickLookupEnabled(_ enabled: Bool) {
        appModel.updatePrefs { $0.doubleClickLookupEnabled = enabled }
        objectWillChange.send()
    }

    var displayWord: String {
        if let lemma = resolution?.lemma, !lemma.isEmpty { return lemma }
        return wordEntry?.word ?? query.trimmed
    }

    var canShowWordSection: Bool {
        wordEntry != nil || !systemGroups.isEmpty
    }

    var lookupStatusText: String? {
        if let statusMessage, !statusMessage.isEmpty { return statusMessage }
        guard canShowWordSection else { return nil }
        if isCollected { return "已查询 \(max(1, lookupCount)) 次 · 学习中" }
        return "已查询 \(max(1, lookupCount)) 次 · 未收藏"
    }

    static func isWordLike(_ raw: String) -> Bool {
        let text = raw.trimmed
        guard !text.isEmpty, text.count <= 40 else { return false }
        if text.contains(where: { "。！？!?;；\n".contains($0) }) { return false }
        let tokens = text.split(whereSeparator: { $0.isWhitespace })
        return !tokens.isEmpty && tokens.count <= 3
    }

    // MARK: Lifecycle

    func show(capture: CaptureResult?, targetApp: NSRunningApplication? = nil) {
        resetState()
        targetApplication = targetApp ?? NSWorkspace.shared.frontmostApplication
        guard let capture else {
            isManual = true
            manualFocusToken += 1
            statusMessage = "手动输入要查询的单词或句子"
            return
        }
        currentSource = capture
        sourceLabel = capture.appName
        query = capture.text
        contextSentence = capture.context
        let text = capture.text.trimmed
        guard !text.isEmpty else {
            isManual = true
            errorMessage = "没有读到选中文本，请手动输入"
            manualFocusToken += 1
            return
        }
        if LanguagePair.detect(for: text) == .zhToEn {
            Task { await handleSentence(text) }
        } else if Self.isWordLike(text) {
            Task { await handleWordQuery(text) }
        } else {
            Task { await handleSentence(text) }
        }
    }

    func showManual(initialText: String? = nil) {
        let keepContext = contextSentence
        let keepSource = currentSource
        let keepLabel = sourceLabel
        resetState()
        currentSource = keepSource
        contextSentence = keepContext
        sourceLabel = keepLabel
        isManual = true
        query = initialText ?? ""
        manualFocusToken += 1
    }

    func submitManual() {
        let text = query.trimmed
        guard !text.isEmpty else {
            statusMessage = "请输入要查询的内容"
            manualFocusToken += 1
            return
        }
        isManual = false
        errorMessage = nil
        if LanguagePair.detect(for: text) == .zhToEn {
            Task { await handleSentence(text) }
        } else if Self.isWordLike(text) {
            Task { await handleWordQuery(text) }
        } else {
            Task { await handleSentence(text) }
        }
    }

    func showRevision(capture: CaptureResult, targetApp: NSRunningApplication?) {
        resetState()
        targetApplication = targetApp
        currentSource = capture
        sourceLabel = capture.appName
        query = capture.text
        isRevisionMode = true
        let text = capture.text.trimmed
        guard !text.isEmpty else {
            errorMessage = "没有读到选中文本"
            return
        }
        runInPlaceRevision(text)
    }

    func switchToRevisionMode() {
        let text = (cleaned?.text ?? query).trimmed
        guard !text.isEmpty else { return }
        isRevisionMode = true
        isSentenceMode = false
        runInPlaceRevision(text)
    }

    private func runInPlaceRevision(_ text: String) {
        generation += 1
        let token = generation
        isCheckingRevision = true
        errorMessage = nil
        let endpoint = appModel.prefs.languageToolEndpoint.trimmed.isEmpty
            ? LanguageToolClient.defaultEndpoint
            : appModel.prefs.languageToolEndpoint.trimmed

        Task { [weak self] in
            // 1. 本地 Harper 毫秒级离线检查
            let harperRes = await Task.detached(priority: .userInitiated) {
                HarperLocalClient.check(text: text, language: "en-US")
            }.value
            await MainActor.run {
                guard let self, self.generation == token else { return }
                self.revisionResult = harperRes
            }
            // 2. 异步融合服务端 LanguageTool
            if let ltRes = try? await LanguageToolClient.check(text: text, language: "en-US", endpoint: endpoint) {
                let merged = RevisionResult(
                    originalText: text,
                    issues: RevisionEngine.mergeIssues([harperRes.issues, ltRes.issues]),
                    activeSources: [.harperLocal, .languageTool]
                )
                await MainActor.run {
                    guard let self, self.generation == token else { return }
                    self.revisionResult = merged
                    self.isCheckingRevision = false
                }
            } else {
                await MainActor.run {
                    guard let self, self.generation == token else { return }
                    self.isCheckingRevision = false
                }
            }
        }
    }

    func replaceInOriginalApp(with newText: String) {
        let pb = NSPasteboard.general
        let previousString = pb.string(forType: .string)
        pb.clearContents()
        pb.setString(newText, forType: .string)

        NotificationCenter.default.post(name: .lexiflowClosePanel, object: nil)
        if let app = targetApplication, app.bundleIdentifier != Bundle.main.bundleIdentifier {
            app.activate(options: [])
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            let src = CGEventSource(stateID: .hidSystemState)
            let vDown = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: true)
            vDown?.flags = .maskCommand
            let vUp = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: false)
            vUp?.flags = .maskCommand
            vDown?.post(tap: .cghidEventTap)
            vUp?.post(tap: .cghidEventTap)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if let previousString {
                pb.clearContents()
                pb.setString(previousString, forType: .string)
            }
        }
    }

    func openRevisionInMainWindow() {
        NotificationCenter.default.post(name: .lexiflowClosePanel, object: nil)
        appModel.openMainWindow(section: .revision)
    }

    private func resetState() {
        generation += 1
        query = ""
        isManual = false
        isLoading = false
        wordEntry = nil
        systemGroups = []
        resolution = nil
        lookupCount = 0
        isCollected = false
        contextSentence = nil
        translation = nil
        cleaned = nil
        errorMessage = nil
        statusMessage = nil
        sourceLabel = nil
        isTranslating = false
        isSentenceMode = false
        isCollecting = false
        isAddingContext = false
        contextDraft = ""
        youdaoWordDetail = nil
        youdaoChineseDetail = nil
        zhExtraEntries = []
        isRevisionMode = false
        revisionResult = nil
        isCheckingRevision = false
        sentenceRevisionIssues = []
        measuredContentHeight = 0
        currentSource = nil
        targetApplication = nil
    }

    // MARK: Word path

    private func handleWordQuery(_ text: String) async {
        generation += 1
        let token = generation
        isLoading = true
        isSentenceMode = false
        wordEntry = nil
        systemGroups = []
        translation = nil
        cleaned = nil
        errorMessage = nil
        statusMessage = nil
        isCollected = false
        resolution = nil

        guard let store = appModel.dictionaryStore else {
            isLoading = false
            errorMessage = "本地词典尚未就绪"
            return
        }
        let outcome = await store.lookup(text)
        guard token == generation else { return }

        resolution = outcome.resolution
        wordEntry = outcome.entry
        if let system = outcome.systemDefinition, !system.isEmpty {
            systemGroups = DictionaryDefinitionFormatter.parseSystemDefinition(system)
        }

        let lemma = outcome.resolution.lemma ?? text.normalizedWordKey
        if let userStore = appModel.userStore {
            _ = try? await userStore.recordLookup(
                query: text,
                normalizedLemma: lemma,
                queryType: "word",
                sourceApp: currentSource?.appName,
                now: Date()
            )
            if let info = try? await userStore.lookupInfo(normalizedLemma: lemma) {
                guard token == generation else { return }
                lookupCount = info.lookupCount
                isCollected = info.existsInVocab
            }
        }

        if outcome.entry == nil && systemGroups.isEmpty {
            isLoading = false
            await handleSentence(text, fallbackFromWord: true)
            return
        }
        isLoading = false
        // 划词弹出时自动美式发音
        if let entry = outcome.entry, entry.language == "en" {
            appModel.speech.speak(text: entry.word, language: "en-US", accent: "us")
        }
        // 异步补充有道英译中结果（优先展示有道音标与释义，离线时保留本地结果）
        let lookupKey = outcome.entry?.word ?? text
        Task { [weak self] in
            let yd = await OnlineDictionaryAggregator.shared.lookupYoudaoEnglish(word: lookupKey)
            await MainActor.run {
                guard let self, self.generation == token else { return }
                self.youdaoWordDetail = yd
            }
        }
        if appModel.prefs.autoCollectAfterLookup,
           outcome.entry != nil,
           !isCollected,
           appModel.canAddContent,
           let source = currentSource,
           source.source != .manual {
            collectCurrent()
        }
        Task { [weak appModel] in
            await appModel?.refreshVocab()
            await appModel?.refreshStats()
        }
    }

    // MARK: Sentence path

    private func handleSentence(_ text: String, fallbackFromWord: Bool = false) async {
        generation += 1
        let token = generation
        defer {
            if token == generation {
                isTranslating = false
                isLoading = false
            }
        }
        isSentenceMode = true
        isTranslating = true
        isLoading = true
        errorMessage = nil
        translation = nil
        if !fallbackFromWord {
            wordEntry = nil
            systemGroups = []
            resolution = nil
        }

        let cleanedResult = await Task.detached(priority: .userInitiated) {
            TextCleaner.clean(text, hint: .auto)
        }.value
        guard token == generation else { return }
        cleaned = cleanedResult

        let pair = LanguagePair.detect(for: cleanedResult.text)
        translationPair = pair
        // 英文句子划词：先秒出本地 Harper + 时态规则 (<10ms 离线)，再异步融合 LanguageTool 深度检查
        if pair == .enToZh {
            let enText = cleanedResult.text
            let endpoint = appModel.prefs.languageToolEndpoint.trimmed.isEmpty
                ? LanguageToolClient.defaultEndpoint
                : appModel.prefs.languageToolEndpoint.trimmed
            Task { [weak self] in
                let harperRes = await Task.detached(priority: .userInitiated) {
                    HarperLocalClient.check(text: enText, language: "en-US")
                }.value
                await MainActor.run {
                    guard let self, self.generation == token else { return }
                    self.sentenceRevisionIssues = harperRes.issues
                }
                if let ltRes = try? await LanguageToolClient.check(text: enText, language: "en-US", endpoint: endpoint) {
                    let merged = RevisionEngine.mergeIssues([harperRes.issues, ltRes.issues])
                    await MainActor.run {
                        guard let self, self.generation == token else { return }
                        self.sentenceRevisionIssues = merged
                    }
                }
            }
        }
        // 中文词语/短语：并行查询有道中译英（获取拼音 + 丰富英文词义）
        if pair == .zhToEn,
           cleanedResult.text.count <= 12,
           !cleanedResult.text.contains(where: { "。！？!?;；\n，,".contains($0) }) {
            let zhQuery = cleanedResult.text
            Task { [weak self] in
                let ydZh = await OnlineDictionaryAggregator.shared.lookupYoudaoChinese(query: zhQuery)
                await MainActor.run {
                    guard let self, self.generation == token else { return }
                    self.youdaoChineseDetail = ydZh
                }
            }
        }
        let preferred = TranslationEngineMode.fromStored(appModel.prefs.translationEngine)
        do {
            let result: TranslationResult
            switch preferred {
            case .baidu:
                if !appModel.prefs.baiduAppID.trimmed.isEmpty, !appModel.baiduSecretKey.trimmed.isEmpty {
                    if let baiduRes = try? await BaiduTranslationClient.translate(
                        text: cleanedResult.text,
                        source: pair.source,
                        target: pair.target,
                        appID: appModel.prefs.baiduAppID,
                        secretKey: appModel.baiduSecretKey,
                        wasCleaned: cleanedResult.wasCleaned
                    ) {
                        result = baiduRes
                    } else {
                        result = try await appModel.translationService.translate(
                            text: cleanedResult.text,
                            source: pair.source,
                            target: pair.target,
                            wasCleaned: cleanedResult.wasCleaned
                        )
                    }
                } else {
                    result = try await appModel.translationService.translate(
                        text: cleanedResult.text,
                        source: pair.source,
                        target: pair.target,
                        wasCleaned: cleanedResult.wasCleaned
                    )
                }
            case .google:
                result = try await appModel.translationService.translate(
                    text: cleanedResult.text,
                    source: pair.source,
                    target: pair.target,
                    wasCleaned: cleanedResult.wasCleaned
                )
            case .local:
                result = try await appModel.translationService.translateLocal(
                    text: cleanedResult.text,
                    source: pair.source,
                    target: pair.target,
                    wasCleaned: cleanedResult.wasCleaned
                )
            }
            guard token == generation else { return }
            translation = result.text
            if pair == .zhToEn, !result.alternatives.isEmpty {
                let rawAlts = result.alternatives
                Task { [weak self] in
                    guard let self else { return }
                    let parsed = await self.buildZhExtraEntries(from: rawAlts)
                    await MainActor.run {
                        guard self.generation == token else { return }
                        self.zhExtraEntries = parsed
                    }
                }
            }
            if cleanedResult.wasCleaned {
                statusMessage = cleanedResult.summary
            }
        } catch is CancellationError {
            return
        } catch {
            guard token == generation else { return }
            errorMessage = error.localizedDescription
        }
    }

    func undoCleaning() {
        guard let cleaned else { return }
        let original = cleaned.original
        Task { await handleSentence(original) }
    }

    // MARK: Collect / copy / speak

    func collectCurrent() {
        guard let userStore = appModel.userStore else { return }
        guard appModel.canAddContent else {
            statusMessage = "试用已到期，暂时无法新增收藏；已有词条仍可复习和导出"
            return
        }
        let queryText = query.trimmed
        guard !queryText.isEmpty else { return }
        let lemma = resolution?.lemma ?? wordEntry?.word ?? queryText
        let displayWord = lemma
        let normalized = (wordEntry?.normalizedWord ?? lemma).normalizedWordKey
        let phonetic = wordEntry?.phoneticUS
        let request = CollectRequest(
            word: displayWord,
            lemma: lemma,
            normalizedLemma: normalized,
            phonetic: phonetic,
            context: contextSentence,
            contextTranslation: translation,
            sourceApp: currentSource?.appName,
            sourceBundleID: currentSource?.bundleID,
            sourceRef: nil,
            tags: wordEntry?.examTags ?? [],
            now: Date()
        )
        isCollecting = true
        Task {
            defer { isCollecting = false }
            do {
                let outcome = try await userStore.collect(request)
                isCollected = true
                lookupCount = outcome.lookupCount
                lastCollectedVocabID = outcome.vocabID
                lastCollectedIsNew = outcome.isNew
                if outcome.isNew {
                    statusMessage = outcome.contextAdded ? "已按原形 \(displayWord) 收藏并保存语境" : "已按原形 \(displayWord) 收藏"
                } else if outcome.contextAdded {
                    statusMessage = "已保存新语境 · 共 \(max(2, lookupCount)) 次查询"
                } else {
                    statusMessage = "已在生词本中 · 已查询 \(max(1, lookupCount)) 次"
                }
                if outcome.isNew {
                    await appModel.refreshVocab()
                    await appModel.refreshStats()
                }
                await appModel.refreshRecentLookups()
            } catch {
                statusMessage = "收藏失败：\(error.localizedDescription)"
            }
        }
    }

    /// 「再存语境」：双击取词可能拿不到完整原句，打开内联语境编辑框让用户补录或修改后保存。
    func beginAddContext() {
        contextDraft = (contextSentence ?? "").trimmed
        isAddingContext = true
    }

    func saveContextDraft() {
        let text = contextDraft.trimmed
        guard !text.isEmpty else {
            statusMessage = "请输入要保存的语境句子"
            return
        }
        guard let userStore = appModel.userStore else { return }
        let queryText = query.trimmed
        guard !queryText.isEmpty else { return }
        guard appModel.canAddContent else {
            statusMessage = "试用已到期，暂时无法新增语境"
            return
        }
        let lemma = resolution?.lemma ?? wordEntry?.word ?? queryText
        let normalized = (wordEntry?.normalizedWord ?? lemma).normalizedWordKey
        let request = CollectRequest(
            word: lemma,
            lemma: lemma,
            normalizedLemma: normalized,
            phonetic: wordEntry?.phoneticUS,
            context: text,
            contextTranslation: translation,
            sourceApp: currentSource?.appName,
            sourceBundleID: currentSource?.bundleID,
            sourceRef: "浮窗再存语境",
            tags: wordEntry?.examTags ?? [],
            now: Date()
        )
        isCollecting = true
        Task {
            defer { isCollecting = false }
            do {
                let outcome = try await userStore.collect(request)
                isCollected = true
                lookupCount = outcome.lookupCount
                if outcome.contextAdded {
                    contextSentence = text
                    isAddingContext = false
                    contextDraft = ""
                    statusMessage = "已保存新语境"
                    await appModel.refreshVocab()
                    await appModel.refreshStats()
                } else {
                    statusMessage = "该语境已保存过，可修改后再存"
                }
                await appModel.refreshRecentLookups()
            } catch {
                statusMessage = "保存语境失败：\(error.localizedDescription)"
            }
        }
    }

    func undoCollect() {
        guard lastCollectedIsNew, let id = lastCollectedVocabID, let userStore = appModel.userStore else { return }
        Task {
            do {
                try await userStore.deleteVocab(vocabID: id, now: Date())
                isCollected = false
                lastCollectedIsNew = false
                lastCollectedVocabID = nil
                statusMessage = "已撤销收藏"
                await appModel.refreshVocab()
                await appModel.refreshStats()
                await appModel.refreshRecentLookups()
            } catch {
                statusMessage = "撤销收藏失败"
            }
        }
    }

    func openVocabulary() {
        NotificationCenter.default.post(name: .lexiflowClosePanel, object: nil)
        appModel.openMainWindow(section: .vocabulary)
    }

    func openReview() {
        NotificationCenter.default.post(name: .lexiflowClosePanel, object: nil)
        appModel.openMainWindow(section: .learning)
        Task { await appModel.beginReview() }
    }

    func openInMainWindow() {
        let word = (wordEntry?.word ?? query).trimmed
        guard !word.isEmpty else { return }
        appModel.section = .translate
        appModel.translateInput = word
        appModel.translateCurrent()
        NotificationCenter.default.post(name: .lexiflowClosePanel, object: nil)
        appModel.openMainWindow(section: .translate)
    }

    func copyCurrent() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let translation, !translation.isEmpty, isSentenceMode {
            pasteboard.setString(translation, forType: .string)
            statusMessage = "已复制译文"
            return
        }
        if let entry = wordEntry {
            let groups = DictionaryDefinitionFormatter.parseChinese(entry.definitionZH)
            let defs = groups.flatMap { $0.senses }.joined(separator: "；")
            pasteboard.setString("\(entry.word) \(entry.phoneticUS ?? "")\n\(defs)", forType: .string)
            statusMessage = "已复制词条"
            return
        }
        if !systemGroups.isEmpty {
            let defs = systemGroups.flatMap { $0.senses }.joined(separator: "；")
            pasteboard.setString(defs, forType: .string)
            statusMessage = "已复制释义"
            return
        }
        pasteboard.setString(query, forType: .string)
        statusMessage = "已复制"
    }

    func speakWord(accent: String = "us") {
        let text = wordEntry?.word ?? displayWord
        appModel.speech.speak(text: text, language: "en", accent: accent)
    }

    func speakEnglishTerm(_ term: String, accent: String = "us") {
        let clean = term.trimmed
        guard !clean.isEmpty else { return }
        appModel.speech.speak(text: clean, language: "en-US", accent: accent)
    }

    /// 将 Google 中译英返回的多条候选词解析并补充本地词典简要中文释义，丰富划词浮窗展示。
    private func buildZhExtraEntries(from alternatives: [String]) async -> [YoudaoChineseDetail.Entry] {
        var terms: [(pos: String, word: String)] = []
        var seen = Set<String>()
        for alt in alternatives {
            let parts = alt.split(separator: ":", maxSplits: 1).map { String($0).trimmed }
            let pos = parts.count == 2 ? Self.shortPOS(parts[0]) : ""
            let body = parts.count == 2 ? parts[1] : alt
            for raw in body.split(whereSeparator: { $0 == "," || $0 == "，" || $0 == ";" || $0 == "；" }) {
                let w = String(raw).trimmed
                guard !w.isEmpty, w.count <= 32 else { continue }
                let key = w.lowercased()
                guard !seen.contains(key) else { continue }
                seen.insert(key)
                terms.append((pos, w))
                if terms.count >= 12 { break }
            }
            if terms.count >= 12 { break }
        }
        guard !terms.isEmpty else { return [] }
        var out: [YoudaoChineseDetail.Entry] = []
        let store = appModel.dictionaryStore
        for item in terms {
            var gloss = ""
            if let store, let entry = await store.lookup(item.word).entry, let zh = entry.definitionZH {
                gloss = zh.replacingOccurrences(of: "\n", with: "；")
                    .split(whereSeparator: { $0 == "；" || $0 == ";" })
                    .prefix(2)
                    .joined(separator: "；")
                    .trimmed
            }
            out.append(.init(pos: item.pos, word: item.word, gloss: gloss))
        }
        return out
    }

    private static func shortPOS(_ raw: String) -> String {
        switch raw.lowercased() {
        case "noun": return "n."
        case "verb": return "v."
        case "adjective": return "adj."
        case "adverb": return "adv."
        case "preposition": return "prep."
        default: return raw
        }
    }

    func speakSentence() {
        let text = translation ?? cleaned?.text ?? query
        let pair = isSentenceMode ? translationPair : .detect(for: query)
        appModel.speech.speak(text: text, language: pair.source)
    }
}
