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
            do {
                let result = try await self.translationService.translate(
                    text: cleaned.text,
                    source: pair.source,
                    target: pair.target,
                    wasCleaned: cleaned.wasCleaned
                )
                if Task.isCancelled { return }
                self.translateOutput = result.text
                self.translateEngineID = result.engineID
                self.translateAlternatives = result.alternatives
                self.translateResult = result
                if !PanelViewModel.isWordLike(text) {
                    self.sentenceAnalysis = SentenceAnalyzer.analyze(sentence: cleaned.text)
                } else {
                    self.sentenceAnalysis = nil
                }
                await self.recordTranslation(
                    sourceText: cleaned.text,
                    resultText: result.text,
                    pair: pair,
                    engine: result.engineID
                )
            } catch is CancellationError {
                return
            } catch {
                if Task.isCancelled { return }
                self.translateError = error.localizedDescription
            }
            self.isTranslating = false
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
        translateOutput = item.resultText
        translatePair = LanguagePair(source: item.sourceLang.isEmpty ? "en" : item.sourceLang,
                                     target: item.targetLang.isEmpty ? "zh-Hans" : item.targetLang)
        cleanedText = nil
        translateError = nil
        translateLookup = nil
        translateLookupInfo = nil
        translateCollected = false
        translateRelationGlosses = [:]
        translateUserExamples = []
        translateDocumentName = nil
        isTranslating = false
        translateTask = nil
        translateLookupToken += 1
        translateEnrichmentLoading = false
        sentenceAnalysis = nil
        if translatePair == .enToZh && PanelViewModel.isWordLike(item.sourceText) {
            let token = translateLookupToken
            translateEnrichmentLoading = true
            Task { [weak self] in await self?.loadTranslateEnrichment(for: item.sourceText, token: token) }
        } else if !PanelViewModel.isWordLike(item.sourceText) {
            sentenceAnalysis = SentenceAnalyzer.analyze(sentence: item.sourceText)
        }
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
