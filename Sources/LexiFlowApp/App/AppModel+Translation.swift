import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import LexiFlowCore

extension AppModel {
    private func loadTranslateEnrichment(for query: String, token: Int) async {
        guard let dictionaryStore else {
            translateEnrichmentLoading = false
            return
        }
        let outcome = await dictionaryStore.lookup(query)
        guard !Task.isCancelled, token == translateLookupToken else { return }
        translateLookup = outcome
        translateEnrichmentLoading = false
        if let entry = outcome.entry, !entry.relations.isEmpty {
            let glosses = await dictionaryStore.glosses(for: entry.relations.map(\.word))
            guard !Task.isCancelled, token == translateLookupToken else { return }
            translateRelationGlosses = glosses
        } else {
            translateRelationGlosses = [:]
        translateUserExamples = []
        }
        if let userStore {
            let normalizedWord = outcome.entry?.normalizedWord ?? (outcome.resolution.lemma ?? outcome.resolution.originalQuery).normalizedWordKey
            let userExamples = (try? await userStore.userExamples(for: normalizedWord)) ?? []
            guard !Task.isCancelled, token == translateLookupToken else { return }
            translateUserExamples = userExamples
        } else {
            translateUserExamples = []
        }
        guard let userStore else { return }
        let normalized = outcome.entry?.normalizedWord
            ?? (outcome.resolution.lemma ?? outcome.resolution.originalQuery).normalizedWordKey
        do {
            _ = try await userStore.recordLookup(
                query: query,
                normalizedLemma: normalized,
                queryType: "translate",
                sourceApp: "LexiFlow",
                now: Date()
            )
            let info = try await userStore.lookupInfo(normalizedLemma: normalized)
            guard token == translateLookupToken else { return }
            translateLookupInfo = info
            await refreshRecentLookups()
        } catch {
            // 查词统计失败不影响翻译结果展示。
        }
    }

    func translateCurrent() {
        let text = translateInput.trimmed
        guard !text.isEmpty else { return }
        let resolvedPair: LanguagePair
        if prefs.autoTranslateDirection {
            resolvedPair = LanguagePair.detect(for: text)
            if translatePair != resolvedPair { translatePair = resolvedPair }
        } else {
            resolvedPair = translatePair
        }
        translateTask?.cancel()
        translateLookupToken += 1
        let lookupToken = translateLookupToken
        translateOutput = ""
        translateEngineID = ""
        translateAlternatives = []
        translateResult = nil
        googleResult = nil
        googleError = nil
        isLoadingGoogle = false
        baiduResult = nil
        baiduError = nil
        isLoadingBaidu = false
        localResult = nil
        localError = nil
        isLoadingLocal = false
        aggregatedWord = nil
        aggregatedError = nil
        isLoadingAggregated = false
        let preferredMode = TranslationEngineMode.fromStored(prefs.translationEngine)
        activeResultTab = preferredMode
        useLocalWordTab = (preferredMode == .local)
        translateError = nil
        cleanedText = nil
        translateLookup = nil
        translateLookupInfo = nil
        translateCollected = false
        translateRelationGlosses = [:]
        translateUserExamples = []
        translateEnrichmentLoading = false
        sentenceAnalysis = nil
        isTranslating = true
        let pair = resolvedPair
        let isSingleWord = pair == .enToZh && PanelViewModel.isWordLike(text) && !text.contains(" ")
        if pair == .enToZh && PanelViewModel.isWordLike(text) {
            translateEnrichmentLoading = true
            Task { [weak self] in
                await self?.loadTranslateEnrichment(for: text, token: lookupToken)
            }
        }
        translateTask = Task { [weak self] in
            guard let self else { return }
            let cleaned = await Task.detached(priority: .userInitiated) {
                TextCleaner.clean(text, hint: .auto)
            }.value
            if Task.isCancelled { return }
            self.cleanedText = cleaned
            if isSingleWord {
                self.sentenceAnalysis = nil
                if !self.useLocalWordTab {
                    await self.loadAggregatedWord(for: cleaned.text, token: lookupToken, forceRefresh: false)
                }
            } else {
                if !PanelViewModel.isWordLike(text) {
                    self.sentenceAnalysis = SentenceAnalyzer.analyze(sentence: cleaned.text)
                } else {
                    self.sentenceAnalysis = nil
                }
                await self.fetchTranslation(for: self.activeResultTab, text: cleaned.text, pair: pair, wasCleaned: cleaned.wasCleaned, token: lookupToken)
            }
            self.isTranslating = false
        }
    }

    func loadAggregatedWord(for word: String, token: Int, forceRefresh: Bool) async {
        isLoadingAggregated = true
        aggregatedError = nil
        defer { if token == translateLookupToken { isLoadingAggregated = false } }
        do {
            let detail = try await OnlineDictionaryAggregator.shared.lookup(word: word, forceRefresh: forceRefresh)
            guard token == translateLookupToken else { return }
            aggregatedWord = detail
            if let zh = detail.primaryTranslationZH, !zh.isEmpty {
                translateOutput = zh
            }
            // 为在线综合返回的近义词/反义词补充本地词典中文释义；本地未收录的短语/生僻词用 Google 批量补齐
            if let dictionaryStore {
                let relWords = detail.synonyms + detail.antonyms
                if !relWords.isEmpty {
                    let extraGlosses = await dictionaryStore.glosses(for: relWords)
                    if token == translateLookupToken {
                        translateRelationGlosses.merge(extraGlosses) { _, new in new }
                    }
                    let missing = relWords.filter {
                        let key = $0.normalizedWordKey
                        return (translateRelationGlosses[key] ?? "").isEmpty
                    }
                    if !missing.isEmpty {
                        let batch = Array(missing.prefix(10))
                        let joined = batch.joined(separator: "\n")
                        if let res = try? await GoogleFreeTranslationClient.translate(text: joined, source: "en", target: "zh-Hans"),
                           token == translateLookupToken {
                            let lines = res.text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            for (idx, word) in batch.enumerated() where idx < lines.count && !lines[idx].isEmpty {
                                translateRelationGlosses[word.normalizedWordKey] = lines[idx]
                            }
                        }
                    }
                }
            }
        } catch {
            guard token == translateLookupToken else { return }
            aggregatedError = error.localizedDescription
            // 网络不行时自动回退到本机离线词典
            if translateEntry != nil {
                useLocalWordTab = true
            }
        }
    }

    func selectWordDetailTab(local: Bool) {
        useLocalWordTab = local
        if !local, aggregatedWord == nil, !isLoadingAggregated {
            let word = (cleanedText?.text ?? translateInput).trimmed
            guard !word.isEmpty else { return }
            Task { await loadAggregatedWord(for: word, token: translateLookupToken, forceRefresh: false) }
        }
    }

    func selectResultTab(_ tab: TranslationEngineMode) {
        activeResultTab = tab
        let text = (cleanedText?.text ?? translateInput).trimmed
        guard !text.isEmpty else { return }
        let pair = translatePair
        let token = translateLookupToken
        switch tab {
        case .google:
            if googleResult == nil && !isLoadingGoogle {
                Task { await fetchTranslation(for: .google, text: text, pair: pair, wasCleaned: cleanedText?.wasCleaned ?? false, token: token) }
            }
        case .baidu:
            if baiduResult == nil && !isLoadingBaidu {
                Task { await fetchTranslation(for: .baidu, text: text, pair: pair, wasCleaned: cleanedText?.wasCleaned ?? false, token: token) }
            }
        case .local:
            if localResult == nil && !isLoadingLocal {
                Task { await fetchTranslation(for: .local, text: text, pair: pair, wasCleaned: cleanedText?.wasCleaned ?? false, token: token) }
            }
        }
    }

    func retryActiveResultTab() {
        let text = (cleanedText?.text ?? translateInput).trimmed
        guard !text.isEmpty else { return }
        let tab = activeResultTab
        switch tab {
        case .google: googleResult = nil; googleError = nil
        case .baidu: baiduResult = nil; baiduError = nil
        case .local: localResult = nil; localError = nil
        }
        Task {
            await fetchTranslation(for: tab, text: text, pair: translatePair, wasCleaned: cleanedText?.wasCleaned ?? false, token: translateLookupToken)
        }
    }

    private func fetchTranslation(for tab: TranslationEngineMode, text: String, pair: LanguagePair, wasCleaned: Bool, token: Int) async {
        switch tab {
        case .google:
            isLoadingGoogle = true
            googleError = nil
            defer { if token == translateLookupToken { isLoadingGoogle = false } }
            do {
                let res = try await GoogleFreeTranslationClient.translate(
                    text: text, source: pair.source, target: pair.target, wasCleaned: wasCleaned
                )
                guard token == translateLookupToken else { return }
                googleResult = res
                translateOutput = res.text
                translateEngineID = res.engineID
                translateAlternatives = res.alternatives
                translateResult = res
                await recordTranslation(sourceText: text, resultText: res.text, pair: pair, engine: res.engineID)
            } catch {
                guard token == translateLookupToken else { return }
                googleError = error.localizedDescription
            }

        case .baidu:
            isLoadingBaidu = true
            baiduError = nil
            defer { if token == translateLookupToken { isLoadingBaidu = false } }
            do {
                let res = try await BaiduTranslationClient.translate(
                    text: text,
                    source: pair.source,
                    target: pair.target,
                    appID: prefs.baiduAppID,
                    secretKey: baiduSecretKey,
                    wasCleaned: wasCleaned
                )
                guard token == translateLookupToken else { return }
                baiduResult = res
                translateOutput = res.text
                translateEngineID = res.engineID
                translateResult = res
                await recordTranslation(sourceText: text, resultText: res.text, pair: pair, engine: res.engineID)
            } catch {
                guard token == translateLookupToken else { return }
                baiduError = error.localizedDescription
            }

        case .local:
            isLoadingLocal = true
            localError = nil
            defer { if token == translateLookupToken { isLoadingLocal = false } }
            do {
                let res = try await translationService.translateLocal(
                    text: text, source: pair.source, target: pair.target, wasCleaned: wasCleaned
                )
                guard token == translateLookupToken else { return }
                localResult = res
                translateOutput = res.text
                translateEngineID = res.engineID
                translateResult = res
                await recordTranslation(sourceText: text, resultText: res.text, pair: pair, engine: res.engineID)
            } catch {
                guard token == translateLookupToken else { return }
                localError = error.localizedDescription
            }
        }
    }

    private func recordTranslation(sourceText: String, resultText: String, pair: LanguagePair, engine: String) async {
        guard let userStore else { return }
        do {
            try await userStore.saveTranslation(
                sourceLang: pair.source,
                targetLang: pair.target,
                engine: engine,
                sourceText: sourceText,
                resultText: resultText,
                now: Date()
            )
            translationHistory = try await userStore.recentTranslations(limit: 30)
        } catch {
            // 历史记录写入失败不影响翻译主流程。
        }
    }

    func refreshTranslationHistory() async {
        guard let userStore else { return }
        do {
            translationHistory = try await userStore.recentTranslations(limit: 30)
        } catch {
            translationHistory = []
        }
    }

    func applyHistoryItem(_ item: TranslationHistoryItem) {
        translateTask?.cancel()
        translateInput = item.sourceText
        translatePair = LanguagePair(source: item.sourceLang.isEmpty ? "en" : item.sourceLang,
                                     target: item.targetLang.isEmpty ? "zh-Hans" : item.targetLang)
        translateCurrent()
    }

    func clearTranslationHistory() async {
        guard let userStore else { return }
        do {
            try await userStore.clearTranslationHistory()
            translationHistory = []
            showToast("已清空翻译历史")
        } catch {
            showToast("清空翻译历史失败")
        }
    }

    func importDocument(_ url: URL) async {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        isImportingDocument = true
        defer { isImportingDocument = false }
        do {
            let extracted = try await Task.detached(priority: .userInitiated) {
                try DocumentTextExtractor.extract(from: url)
            }.value
            let limit = 10000
            let truncated = extracted.text.count > limit
            translateDocumentName = extracted.fileName
            translateInput = truncated ? String(extracted.text.prefix(limit)) : extracted.text
            translateOutput = ""
        translateEngineID = ""
        translateAlternatives = []
        translateResult = nil
            cleanedText = nil
            translateError = nil
            translateLookup = nil
            translateLookupInfo = nil
            translateCollected = false
            translateRelationGlosses = [:]
        translateUserExamples = []
            showToast(truncated ? "已导入 \(extracted.fileName)（仅取前 \(limit) 字符）" : "已导入 \(extracted.fileName)")
            translateCurrent()
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func collectTranslateEntry() async {
        guard let entry = translateEntry else {
            showToast("暂无可收藏的词条")
            return
        }
        guard canAddContent else {
            showToast("试用已到期：已有词条仍可学习和导出")
            return
        }
        guard let userStore else { return }
        let text = translateInput.trimmed
        let isWord = PanelViewModel.isWordLike(text)
        let fullText = cleanedText?.text ?? text
        let context: String?
        if isWord {
            if translateDocumentName != nil {
                context = ContextSentence.sentence(containing: entry.word, in: fullText)
            } else {
                context = nil
            }
        } else {
            context = fullText
        }
        let contextTranslation: String? = (isWord || translateOutput.isEmpty) ? nil : translateOutput
        let sourceRef = translateDocumentName.map { "文档 · \($0)" } ?? "翻译中心"
        let sourceApp = translateDocumentName == nil ? "LexiFlow" : "文档翻译"
        do {
            let outcome = try await userStore.collect(CollectRequest(
                word: entry.word,
                lemma: entry.word,
                normalizedLemma: entry.normalizedWord,
                phonetic: entry.phoneticUS ?? entry.phoneticUK,
                context: context,
                contextTranslation: contextTranslation,
                sourceApp: sourceApp,
                sourceBundleID: Bundle.main.bundleIdentifier,
                sourceRef: sourceRef,
                now: Date()
            ))
            translateCollected = true
            translateLookupInfo = try await userStore.lookupInfo(normalizedLemma: entry.normalizedWord)
            await refreshVocab()
            await refreshStats()
            if outcome.isNew {
                showToast("已加入生词本「\(entry.word)」", actionTitle: "撤销", duration: 5.0) { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, let store = self.userStore else { return }
                        try? await store.deleteVocab(vocabID: outcome.vocabID, now: Date())
                        self.translateCollected = false
                        self.translateLookupInfo = try? await store.lookupInfo(normalizedLemma: entry.normalizedWord)
                        await self.refreshVocab()
                        await self.refreshStats()
                    }
                }
            } else {
                showToast("已更新收藏「\(entry.word)」", actionTitle: "去复习", duration: 5.0) { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.section = .learning
                        await self?.beginReview()
                    }
                }
            }
        } catch {
            showToast("收藏失败：\(error.localizedDescription)")
        }
    }

    func removeTranslateEntryFromVocab() async {
        guard let entry = translateEntry, let userStore else { return }
        if let match = vocab.first(where: { $0.normalizedLemma == entry.normalizedWord }) {
            await deleteVocabWithUndo(id: match.id)
            translateCollected = false
            translateLookupInfo = try? await userStore.lookupInfo(normalizedLemma: entry.normalizedWord)
        }
    }

    func openLessonPlayer() {
        guard translateEntry != nil else { return }
        showLessonPlayer = true
    }

    func saveTranslatedSentence() async {
        guard canAddContent else {
            showToast("试用已到期：已有内容仍可学习和导出")
            return
        }
        guard let userStore else { return }
        let text = (cleanedText?.text ?? translateInput).trimmed
        guard !text.isEmpty else { return }
        do {
            _ = try await userStore.saveSentence(
                text: text,
                translation: translateOutput.isEmpty ? nil : translateOutput,
                sourceApp: "LexiFlow",
                now: Date()
            )
            await refreshSavedSentences()
            showToast("已收藏句子", actionTitle: "查看") { [weak self] in
                self?.section = .savedSentences
            }
        } catch {
            showToast("收藏句子失败")
        }
    }

    func swapTranslatePair() {
        updatePrefs { $0.autoTranslateDirection = false }
        translatePair = LanguagePair(source: translatePair.target, target: translatePair.source)
        if !translateOutput.isEmpty {
            let oldInput = translateInput
            translateInput = translateOutput
            translateOutput = oldInput
        }
    }

    func pasteIntoSentenceInput() {
        if let string = NSPasteboard.general.string(forType: .string), !string.trimmed.isEmpty {
            translateInput = string
        }
    }

    func undoTextCleaning() {
        guard let cleaned = cleanedText else { return }
        translateInput = cleaned.original
        cleanedText = nil
        translateOutput = ""
        translateEngineID = ""
        translateAlternatives = []
        translateResult = nil
        translateError = nil
    }
}
