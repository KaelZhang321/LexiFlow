import Foundation
import SwiftUI
import AppKit
import LexiFlowCore

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case today, translate, vocabulary, learning, dictionary, statistics, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "今日"
        case .translate: return "翻译中心"
        case .vocabulary: return "生词本"
        case .learning: return "深度学习"
        case .dictionary: return "词典中心"
        case .statistics: return "学习统计"
        case .settings: return "偏好设置"
        }
    }

    var systemImage: String {
        switch self {
        case .today: return "sun.max"
        case .translate: return "character.book.closed"
        case .vocabulary: return "book"
        case .learning: return "graduationcap"
        case .dictionary: return "text.book.closed"
        case .statistics: return "chart.bar.xaxis"
        case .settings: return "gearshape"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    // MARK: Lifecycle state
    @Published var isReady = false
    @Published var bootstrapError: String?
    @Published var section: AppSection = .translate
    @Published var toast: String?
    @Published var showOnboarding = false
    @Published var showSettings = false

    // MARK: Preferences / license
    private let prefsSuite = "com.lexiflow.app"
    private let prefsKey = "lexiflow.preferences.v1"
    @Published var prefs: AppPreferences
    @Published var trialState: TrialState = .trial(daysLeft: LicenseStateMachine.trialDays)
    @Published var licenseKeyInput = ""
    @Published var settingsAccessibilityTrusted = AccessibilityPermission.isTrusted
    @Published var translationAvailabilityText = "检查中…"

    // MARK: Services
    private(set) var userStore: UserStore?
    private(set) var dictionaryStore: DictionaryStore?
    let translationService = AppleTranslationService()
    let speech = SpeechService()
    let selectionCapture = SelectionCaptureService()
    private let licenseKeychain = KeychainStore(service: "com.lexiflow.app.license")
    private var bootstrapped = false

    // MARK: Vocabulary
    @Published var vocab: [VocabItem] = []
    @Published var vocabSearch = ""
    @Published var vocabFilter: VocabFilter = .active
    @Published var selectedVocabID: String?
    @Published var selectedVocab: VocabItem?
    @Published var selectedContexts: [VocabContext] = []
    @Published var selectedEntry: WordEntry?
    @Published var selectedSystemDefinition: String?

    // MARK: Stats / dictionary
    @Published var stats: VocabStats = VocabStats()
    @Published var dailyPoints: [DailyReviewPoint] = []
    @Published var sources: [DictionarySourceInfo] = []
    @Published var dictionarySearchText = ""
    @Published var dictionaryResults: [WordEntry] = []
    @Published var dictionarySelectedEntry: WordEntry?
    @Published var dictionarySearchMilliseconds = 0

    // MARK: Translate center
    @Published var translatePair: LanguagePair = .enToZh
    @Published var translateInput = ""
    @Published var translateOutput = ""
    @Published var cleanedText: CleanedText?
    @Published var isTranslating = false
    @Published var translateError: String?
    @Published var translateTask: Task<Void, Never>?
    @Published var translateLookup: LookupOutcome?
    @Published var translateLookupInfo: LookupInfo?
    @Published var translateCollected = false
    @Published var translateEnrichmentLoading = false
    @Published var showLessonPlayer = false
    @Published var sentenceAnalysis: SentenceAnalysis?
    @Published var translateDocumentName: String?
    @Published var translationHistory: [TranslationHistoryItem] = []
    @Published var isImportingDocument = false
    private var translateLookupToken = 0

    // MARK: Review
    let reviewSession = ReviewSessionModel()

    private init() {
        let defaults = UserDefaults(suiteName: prefsSuite)
        if let data = defaults?.data(forKey: prefsKey) {
            prefs = PreferencesCodec.decode(data)
        } else {
            prefs = AppPreferences()
        }
    }

    // MARK: Bootstrap

    func bootstrap() async {
        guard !bootstrapped else { return }
        bootstrapped = true

        if prefs.trialStartedAt == nil {
            updatePrefs { $0.trialStartedAt = Date() }
        }
        showOnboarding = !prefs.onboardingCompleted
        refreshTrialState()

        let dictionaryPath = AppPaths.dictionaryPath
        let userDBPath = AppPaths.userDatabasePath
        do {
            let opened = try await Task.detached(priority: .userInitiated) { () -> (UserStore, DictionaryStore) in
                let user = try UserStore.openRecovering(path: userDBPath)
                let dictionary = try DictionaryStore(path: dictionaryPath)
                return (user, dictionary)
            }.value
            userStore = opened.0
            dictionaryStore = opened.1
            sources = await opened.1.sources()
            reviewSession.configure(store: opened.0) { [weak self] in
                self?.prefs.schedulerConfig ?? SchedulerConfig()
            }
            isReady = true
            await refreshAll()
            Task { await refreshTranslationAvailability() }
        } catch {
            bootstrapError = "初始化本地词库或数据库失败：\(error.localizedDescription)"
            isReady = true
        }
    }

    private func persistPrefs() {
        UserDefaults(suiteName: prefsSuite)?.set(PreferencesCodec.encode(prefs), forKey: prefsKey)
    }

    func updatePrefs(_ transform: (inout AppPreferences) -> Void) {
        var next = prefs
        transform(&next)
        prefs = next
        persistPrefs()
        refreshTrialState()
        showOnboarding = !next.onboardingCompleted
    }

    func completeOnboarding() {
        updatePrefs { $0.onboardingCompleted = true }
    }

    func refreshTrialState() {
        let key = licenseKeychain.read()
        trialState = LicenseStateMachine.evaluate(
            trialStartedAt: prefs.trialStartedAt,
            licenseKey: key,
            now: Date()
        )
    }

    var canAddContent: Bool { trialState.canAddContent }

    func activateLicense() {
        let key = licenseKeyInput.trimmed
        guard !key.isEmpty else {
            showToast("请输入许可证密钥")
            return
        }
        do {
            let payload = try LicenseVerifier.verify(key: key)
            licenseKeychain.save(key)
            refreshTrialState()
            licenseKeyInput = ""
            showToast("已激活：\(payload.variant) 许可")
        } catch {
            showToast("许可证无效或已损坏")
        }
    }

    // MARK: Refresh

    func refreshAll() async {
        await refreshVocab()
        await refreshStats()
        await refreshDictionarySources()
        await refreshTranslationHistory()
    }

    func refreshVocab() async {
        guard let userStore else { return }
        do {
            let search = vocabSearch
            let filter = vocabFilter
            let items = try await userStore.fetchVocab(search: search, filter: filter, limit: 500)
            vocab = items
            if let id = selectedVocabID, let match = items.first(where: { $0.id == id }) {
                selectedVocab = match
            } else if selectedVocabID == nil || selectedVocab == nil {
                selectedVocab = nil
            }
            if let selectedID = selectedVocabID {
                await loadVocabDetail(id: selectedID)
            }
        } catch {
            showToast("读取生词本失败：\(error.localizedDescription)")
        }
    }

    func refreshStats() async {
        guard let userStore else { return }
        do {
            stats = try await userStore.stats(now: Date(), config: prefs.schedulerConfig)
            dailyPoints = try await userStore.dailyReviewPoints(days: 14, now: Date(), dayBoundaryHour: prefs.schedulerConfig.dayBoundaryHour)
        } catch {
            showToast("读取统计失败：\(error.localizedDescription)")
        }
    }

    func refreshDictionarySources() async {
        guard let dictionaryStore else { return }
        sources = await dictionaryStore.sources()
    }

    func refreshTranslationAvailability() async {
        let label: String
        switch await translationService.availability(from: "en", to: "zh-Hans") {
        case .installed: label = "英语 → 简体中文 语言包已安装（设备端）"
        case .needsDownload: label = "需要下载语言包（系统设置 → 翻译）"
        case .unsupported: label = "当前系统不支持该语言对"
        }
        translationAvailabilityText = label
    }

    // MARK: Vocabulary detail

    func selectVocab(_ id: String?) {
        selectedVocabID = id
        if let id {
            Task { await loadVocabDetail(id: id) }
        } else {
            selectedVocab = nil
            selectedContexts = []
            selectedEntry = nil
            selectedSystemDefinition = nil
        }
    }

    private func loadVocabDetail(id: String) async {
        guard let userStore, let dictionaryStore else { return }
        do {
            let item = try await userStore.fetchVocabItem(id: id)
            let contexts = try await userStore.contexts(for: id)
            guard selectedVocabID == id else { return }
            selectedVocab = item
            selectedContexts = contexts
            if let item {
                let outcome = await dictionaryStore.lookup(item.lemma)
                if selectedVocabID == id {
                    selectedEntry = outcome.entry
                    selectedSystemDefinition = outcome.systemDefinition
                }
            }
        } catch {
            showToast("读取词条详情失败")
        }
    }

    func addContextToSelected(_ sentence: String) async {
        guard let userStore, let id = selectedVocabID else { return }
        let trimmed = sentence.trimmed
        guard !trimmed.isEmpty else { return }
        do {
            _ = try await userStore.addContext(vocabID: id, sentence: trimmed, now: Date())
            await loadVocabDetail(id: id)
            await refreshStats()
            showToast("已添加上下文")
        } catch {
            showToast("添加上下文失败")
        }
    }

    func updateNoteForSelected(_ note: String) async {
        guard let userStore, let id = selectedVocabID else { return }
        do {
            try await userStore.updateNote(vocabID: id, note: note, now: Date())
            await loadVocabDetail(id: id)
        } catch {
            showToast("保存备注失败")
        }
    }

    func updateTagsForSelected(_ tags: [String]) async {
        guard let userStore, let id = selectedVocabID else { return }
        do {
            try await userStore.updateTags(vocabID: id, tags: tags, now: Date())
            await refreshVocab()
        } catch {
            showToast("保存标签失败")
        }
    }

    func archiveSelected(_ archived: Bool) async {
        guard let userStore, let id = selectedVocabID else { return }
        do {
            try await userStore.setArchived(vocabID: id, archived: archived, now: Date())
            await refreshVocab()
            await refreshStats()
        } catch {
            showToast("归档操作失败")
        }
    }

    func deleteContext(_ id: String) async {
        guard let userStore, let vocabID = selectedVocabID else { return }
        do {
            try await userStore.deleteContext(id: id, now: Date())
            await loadVocabDetail(id: vocabID)
        } catch {
            showToast("删除语境失败")
        }
    }

    func deleteSelectedVocab() async {
        guard let userStore, let id = selectedVocabID else { return }
        do {
            try await userStore.deleteVocab(vocabID: id, now: Date())
            selectedVocabID = nil
            selectedVocab = nil
            selectedContexts = []
            await refreshVocab()
            await refreshStats()
            showToast("已删除词条")
        } catch {
            showToast("删除失败")
        }
    }

    // MARK: Translate center

    func translateCurrent() {
        let text = translateInput.trimmed
        guard !text.isEmpty else { return }
        translateTask?.cancel()
        translateLookupToken += 1
        let lookupToken = translateLookupToken
        translateOutput = ""
        translateError = nil
        cleanedText = nil
        translateLookup = nil
        translateLookupInfo = nil
        translateCollected = false
        translateEnrichmentLoading = false
        sentenceAnalysis = nil
        isTranslating = true
        let pair = translatePair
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

    private func loadTranslateEnrichment(for query: String, token: Int) async {
        guard let dictionaryStore else {
            translateEnrichmentLoading = false
            return
        }
        let outcome = await dictionaryStore.lookup(query)
        guard !Task.isCancelled, token == translateLookupToken else { return }
        translateLookup = outcome
        translateEnrichmentLoading = false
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
        } catch {
            // 查词统计失败不影响翻译结果展示。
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
        translateDocumentName = nil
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

    var translateEntry: WordEntry? { translateLookup?.entry }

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
            cleanedText = nil
            translateError = nil
            translateLookup = nil
            translateLookupInfo = nil
            translateCollected = false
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
            showToast(outcome.isNew ? "已收藏 \(entry.word)" : "已更新收藏 \(entry.word)")
        } catch {
            showToast("收藏失败：\(error.localizedDescription)")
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
            showToast("已收藏句子")
        } catch {
            showToast("收藏句子失败")
        }
    }

    func swapTranslatePair() {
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
        translateError = nil
    }

    // MARK: Dictionary center

    func searchDictionary(_ query: String) async {
        let trimmed = query.trimmed
        dictionarySearchText = query
        guard !trimmed.isEmpty else {
            dictionaryResults = []
            dictionarySelectedEntry = nil
            dictionarySearchMilliseconds = 0
            return
        }
        guard let dictionaryStore else { return }
        let started = Date()
        let results = await dictionaryStore.search(trimmed, limit: 60)
        if Task.isCancelled { return }
        dictionarySearchMilliseconds = Int(Date().timeIntervalSince(started) * 1000)
        if dictionarySearchText.trimmed == trimmed {
            dictionaryResults = results
            if let selected = dictionarySelectedEntry, results.contains(where: { $0.id == selected.id }) == false {
                dictionarySelectedEntry = results.first
            } else if dictionarySelectedEntry == nil {
                dictionarySelectedEntry = results.first
            }
        }
    }

    // MARK: Export / backup / import

    func exportCSV() async {
        guard let userStore else { return }
        guard let url = await presentSavePanel(name: "LexiFlow-生词本.csv", allowedType: "csv") else { return }
        do {
            let count = try await userStore.exportCSV(to: url, now: Date())
            showToast("已导出 \(count) 行到 \(url.lastPathComponent)")
        } catch {
            showToast("导出失败：\(error.localizedDescription)")
        }
    }

    func exportBackup() async {
        guard let userStore else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd"
        let name = "LexiFlow-Backup-\(formatter.string(from: Date())).sqlite"
        guard let url = await presentSavePanel(name: name, allowedType: "sqlite") else { return }
        do {
            try await userStore.backup(to: url)
            updatePrefs { $0.hasCompletedFirstBackup = true }
            showToast("已导出本地备份")
        } catch {
            showToast("备份失败：\(error.localizedDescription)")
        }
    }

    func importCSV() async {
        guard let userStore else { return }
        guard let url = await presentOpenPanel(allowedType: "csv") else { return }
        do {
            let summary = try await userStore.importCSV(from: url, now: Date())
            await refreshVocab()
            await refreshStats()
            showToast("导入完成：新增 \(summary.added)，合并 \(summary.merged)，语境 +\(summary.contextsAdded)")
        } catch {
            showToast("导入失败：\(error.localizedDescription)")
        }
    }

    private func presentSavePanel(name: String, allowedType: String) async -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [.init(filenameExtension: allowedType) ?? .data]
        panel.canCreateDirectories = true
        return await withCheckedContinuation { continuation in
            if let window = NSApp.keyWindow ?? NSApp.mainWindow {
                panel.beginSheetModal(for: window) { response in
                    continuation.resume(returning: response == .OK ? panel.url : nil)
                }
            } else {
                let response = panel.runModal()
                continuation.resume(returning: response == .OK ? panel.url : nil)
            }
        }
    }

    private func presentOpenPanel(allowedType: String) async -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: allowedType) ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        return await withCheckedContinuation { continuation in
            if let window = NSApp.keyWindow ?? NSApp.mainWindow {
                panel.beginSheetModal(for: window) { response in
                    continuation.resume(returning: response == .OK ? panel.url : nil)
                }
            } else {
                let response = panel.runModal()
                continuation.resume(returning: response == .OK ? panel.url : nil)
            }
        }
    }

    /// 打开用户选择的本地备份文件恢复（覆盖当前用户库前先打开确认）。
    func restoreBackup() async {
        guard let url = await presentOpenPanel(allowedType: "sqlite") else { return }
        _ = url
        showToast("V1 暂不支持在应用内覆盖恢复，请将备份文件替换后重启")
    }

    // MARK: Accessibility

    func requestAccessibilityPermission() {
        _ = AccessibilityPermission.requestPrompt()
        settingsAccessibilityTrusted = AccessibilityPermission.isTrusted
    }

    func refreshAccessibilityStatus() {
        settingsAccessibilityTrusted = AccessibilityPermission.isTrusted
    }

    func openAccessibilitySettings() {
        AccessibilityPermission.openSystemSettings()
    }

    // MARK: Toast

    func addManualWord(_ raw: String) async {
        let word = raw.trimmed
        guard !word.isEmpty else { return }
        guard canAddContent else {
            showToast("试用已到期：已有词条仍可学习和导出")
            return
        }
        guard let userStore else { return }
        do {
            var entry: WordEntry?
            if let dictionaryStore {
                entry = await dictionaryStore.lookup(word).entry
            }
            let displayWord = entry?.word ?? word
            _ = try await userStore.collect(CollectRequest(
                word: displayWord,
                lemma: displayWord,
                normalizedLemma: entry?.normalizedWord ?? word.normalizedWordKey,
                phonetic: entry?.phoneticUS ?? entry?.phoneticUK,
                sourceApp: "LexiFlow",
                sourceRef: "手动添加",
                now: Date()
            ))
            await refreshVocab()
            await refreshStats()
            showToast("已添加 \(displayWord)")
        } catch {
            showToast("添加失败：\(error.localizedDescription)")
        }
    }

    func showToast(_ message: String) {
        toast = message
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            if self?.toast == message {
                self?.toast = nil
            }
        }
    }

    // MARK: Review

    func beginReview(mode: ReviewMode? = nil) async {
        guard let store = userStore else { return }
        reviewSession.configure(store: store) { [weak self] in
            self?.prefs.schedulerConfig ?? SchedulerConfig()
        }
        reviewSession.mode = mode ?? prefs.reviewMode
        await reviewSession.start(newSession: true)
    }

    // MARK: Main window helpers

    var openWindowAction: ((String) -> Void)?

    func openMainWindow(section: AppSection? = nil) {
        if let section { self.section = section }
        openWindowAction?("main")
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            if let window = NSApp.windows.first(where: { $0.styleMask.contains(.titled) }) {
                window.makeKeyAndOrderFront(nil)
            }
        }
    }
}
