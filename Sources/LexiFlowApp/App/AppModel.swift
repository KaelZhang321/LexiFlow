import Foundation
import SwiftUI
import Combine
import AppKit
import LexiFlowCore

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case today, translate, revision, dictionary, vocabulary, learning, statistics, savedSentences, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "今日"
        case .translate: return "翻译"
        case .revision: return "修订"
        case .dictionary: return "词典"
        case .vocabulary: return "生词本"
        case .learning: return "学习"
        case .statistics: return "统计"
        case .savedSentences: return "收藏句子"
        case .settings: return "设置"
        }
    }

    var systemImage: String {
        switch self {
        case .today: return "sun.max"
        case .translate: return "character.book.closed"
        case .revision: return "checkmark.bubble"
        case .dictionary: return "text.book.closed"
        case .vocabulary: return "star"
        case .learning: return "graduationcap"
        case .statistics: return "chart.bar.xaxis"
        case .savedSentences: return "bookmark"
        case .settings: return "gearshape"
        }
    }

    var selectedSystemImage: String {
        switch self {
        case .today: return "sun.max.fill"
        case .translate: return "character.book.closed.fill"
        case .revision: return "checkmark.bubble.fill"
        case .dictionary: return "text.book.closed.fill"
        case .vocabulary: return "star.fill"
        case .learning: return "graduationcap.fill"
        case .statistics: return "chart.bar.xaxis"
        case .savedSentences: return "bookmark.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

enum VocabSortOrder: String, CaseIterable, Identifiable {
    case recentAdded, alphabetical, lookupCount, nextDue, strength

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recentAdded: return "最近加入"
        case .alphabetical: return "字母 A–Z"
        case .lookupCount: return "查询次数"
        case .nextDue: return "下次复习"
        case .strength: return "记忆强度"
        }
    }
}

enum SettingsCategory: String, CaseIterable, Identifiable {
    case general, capture, voice, learning, ai, shortcuts, data, license, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "通用"
        case .capture: return "取词与浮窗"
        case .voice: return "语音"
        case .learning: return "学习"
        case .ai: return "AI 助手"
        case .shortcuts: return "快捷键"
        case .data: return "数据与备份"
        case .license: return "许可"
        case .about: return "关于与隐私"
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "gearshape.fill"
        case .capture: return "hand.tap.fill"
        case .voice: return "speaker.wave.2.fill"
        case .learning: return "graduationcap.fill"
        case .ai: return "sparkles"
        case .shortcuts: return "command"
        case .data: return "externaldrive.fill"
        case .license: return "key.fill"
        case .about: return "info.circle.fill"
        }
    }

    var badgeTint: Color {
        switch self {
        case .general: return LFColor.textSecondary
        case .capture: return LFColor.accent
        case .voice: return LFColor.posVerb
        case .learning: return LFColor.success
        case .ai: return LFColor.ai
        case .shortcuts: return LFColor.info
        case .data: return LFColor.warning
        case .license: return LFColor.posAdj
        case .about: return LFColor.textTertiary
        }
    }

    var searchKeywords: String {
        switch self {
        case .general: return "外观 主题 浅色 深色 强调色 字号 首页"
        case .capture: return "划词 双击取词 排除应用 自动收藏 浮窗 位置 辅助功能 权限 剪贴板"
        case .voice: return "语音 播报 Kokoro 神经语音 Heart Michael 发音 下载"
        case .learning: return "学习 FSRS 保留率 新词 复习 限额 模式 每日提醒 通知"
        case .ai: return "AI 助手 BYOK OpenAI Anthropic Ollama 本地模型 API Key 钥匙串"
        case .shortcuts: return "快捷键 热键 录制 冲突 划词 截图 迷你复习"
        case .data: return "数据 备份 CSV 导入 导出 Anki 例句"
        case .license: return "许可 试用 激活 密钥 Ed25519"
        case .about: return "关于 版本 引导 词典 隐私 许可"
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
    @Published var toastItem: LFToastItem?
    @Published var showOnboarding = false
    @Published var showSettings = false
    @Published var showCommandPalette = false
    @Published var showAIAssistant = false
    @Published var isReviewFocusActive = false
    @Published var isAIQuizFocusActive = false
    @Published var settingsCategory: SettingsCategory = .general
    @Published var settingsHighlightTerm: String?
    @Published var globalSearchText = ""
    @Published var globalSearchResults: [WordEntry] = []
    @Published var recentLookups: [String] = []
    var globalSearchTask: Task<Void, Never>?

    // MARK: Preferences / license
    private let prefsSuite = "com.lexiflow.app"
    private let prefsKey = "lexiflow.preferences.v1"
    @Published var prefs: AppPreferences
    @Published var trialState: TrialState = .trial(daysLeft: LicenseStateMachine.trialDays)
    @Published var licenseKeyInput = ""
    @Published var settingsAccessibilityTrusted = AccessibilityPermission.isTrusted
    private var accessibilityPollTask: Task<Void, Never>?
    private var activationObserver: NSObjectProtocol?
    @Published var translationAvailabilityText = "检查中…"

    // MARK: Services
    private(set) var userStore: UserStore?
    private(set) var dictionaryStore: DictionaryStore?
    let translationService = AppleTranslationService()
    let modelAssets = ModelAssetManager()
    let reminderService = ReminderService()
    private var cancellables = Set<AnyCancellable>()
    let speech = SpeechService()
    let selectionCapture = SelectionCaptureService()
    private let licenseKeychain = KeychainStore(service: "com.lexiflow.app.license")
    private var bootstrapped = false

    // MARK: AI BYOK (isolated ObservableObject to avoid app-wide re-renders during streaming)
    let ai = AIAssistantModel()
    let aiQuiz = AIQuizModel()

    // MARK: Vocabulary
    @Published var vocab: [VocabItem] = []
    @Published var vocabSearch = ""
    @Published var vocabFilter: VocabFilter = .active
    @Published var vocabSort: VocabSortOrder = .recentAdded
    @Published var vocabSelectedTag: String? = nil
    @Published var vocabCardMeta: [String: VocabCardMeta] = [:]
    @Published var vocabFilterCounts: [VocabFilter: Int] = [:]
    @Published var allTags: [TagCount] = []
    @Published var selectedVocabID: String?
    @Published var selectedVocab: VocabItem?
    @Published var selectedContexts: [VocabContext] = []
    @Published var selectedReviewLogs: [ReviewLogEntry] = []
    @Published var selectedEntry: WordEntry?
    @Published var selectedSystemDefinition: String?
    @Published var selectedRelationGlosses: [String: String] = [:]
    @Published var selectedUserExamples: [WordExample] = []

    // MARK: Saved Sentences
    @Published var savedSentences: [SavedSentence] = []
    @Published var savedSentencesSearch = ""

    // MARK: Stats / dictionary
    @Published var stats: VocabStats = VocabStats()
    @Published var dailyPoints: [DailyReviewPoint] = []
    @Published var heatmapPoints: [DailyReviewPoint] = []
    @Published var extendedStats: ExtendedStats = ExtendedStats()
    @Published var statsRangeDays: Int? = 30
    @Published var sources: [DictionarySourceInfo] = []
    @Published var dictionarySearchText = ""
    @Published var dictionaryResults: [WordEntry] = []
    @Published var dictionarySelectedEntry: WordEntry?
    @Published var dictionarySelectedGlosses: [String: String] = [:]
    @Published var featuredDictionaryWords: [WordEntry] = []
    @Published var dictionarySearchMilliseconds = 0

    // MARK: Translate center
    @Published var translatePair: LanguagePair = .enToZh
    @Published var translateInput = ""
    @Published var translateOutput = ""
    @Published var translateEngineID = ""
    @Published var translateAlternatives: [String] = []
    @Published var translateResult: TranslationResult?
    @Published var activeResultTab: TranslationEngineMode = .google
    @Published var googleResult: TranslationResult?
    @Published var googleError: String?
    @Published var isLoadingGoogle = false
    @Published var baiduResult: TranslationResult?
    @Published var baiduError: String?
    @Published var isLoadingBaidu = false
    @Published var localResult: TranslationResult?
    @Published var localError: String?
    @Published var isLoadingLocal = false
    @Published var aggregatedWord: AggregatedWordDetail?
    @Published var aggregatedError: String?
    @Published var isLoadingAggregated = false

    private let baiduSecretDefaultsKey = "lexiflow.baiduSecretKey"

    var baiduSecretKey: String {
        get { UserDefaults.standard.string(forKey: baiduSecretDefaultsKey) ?? "" }
        set {
            UserDefaults.standard.set(newValue, forKey: baiduSecretDefaultsKey)
            objectWillChange.send()
        }
    }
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
    @Published var translateRelationGlosses: [String: String] = [:]
    @Published var translateUserExamples: [WordExample] = []
    @Published var translateBackStack: [TranslateNavigationSnapshot] = []
    @Published var translateForwardStack: [TranslateNavigationSnapshot] = []
    @Published var translateDocumentName: String?
    @Published var translationHistory: [TranslationHistoryItem] = []
    @Published var isImportingDocument = false
    var translateLookupToken = 0

    // MARK: Review
    let reviewSession = ReviewSessionModel()

    private init() {
        let standard = UserDefaults.standard
        if let data = standard.data(forKey: prefsKey) {
            prefs = PreferencesCodec.decode(data)
        } else if let legacy = UserDefaults(suiteName: prefsSuite)?.data(forKey: prefsKey) {
            prefs = PreferencesCodec.decode(legacy)
            standard.set(legacy, forKey: prefsKey)
        } else {
            prefs = AppPreferences()
        }
        LFColor.useSystemAccent = (prefs.accentStyle == "system")
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAccessibilityStatus()
            }
        }
    }

    // MARK: Bootstrap

    func bootstrap() async {
        guard !bootstrapped else { return }
        bootstrapped = true
        speech.preferredVoice = NeuralSpeechVoice(rawValue: prefs.neuralVoice) ?? .heart
        if !prefs.onboardingCompleted, FileManager.default.fileExists(atPath: AppPaths.userDatabasePath) {
            prefs.onboardingCompleted = true
            persistPrefs()
        }
        showOnboarding = !prefs.onboardingCompleted
        // 仅订阅 isActive 变更驱动专注模式切换，避免每次复习状态/语音进度刷新触发全局重绘。
        reviewSession.$isActive
            .removeDuplicates()
            .sink { [weak self] active in
                self?.isReviewFocusActive = active
            }
            .store(in: &cancellables)
        aiQuiz.$isActive
            .removeDuplicates()
            .sink { [weak self] active in
                self?.isAIQuizFocusActive = active
            }
            .store(in: &cancellables)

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
            featuredDictionaryWords = await opened.1.featuredWords(limit: 6)
            reviewSession.configure(
                store: opened.0,
                configProvider: { [weak self] in self?.prefs.schedulerConfig ?? SchedulerConfig() },
                entryProvider: { word in await opened.1.lookup(word).entry },
                glossProvider: { words in await opened.1.glosses(for: words) }
            )
            isReady = true
            await refreshAll()
            applyInitialHomeSection()
            Task { await refreshTranslationAvailability() }
        } catch {
            bootstrapError = "初始化本地词库或数据库失败：\(error.localizedDescription)"
            isReady = true
        }
    }

    private func persistPrefs() {
        UserDefaults.standard.set(PreferencesCodec.encode(prefs), forKey: prefsKey)
    }

    private func notifyPrefsChanged() {
        NotificationCenter.default.post(name: .lexiflowPrefsChanged, object: nil)
    }

    func updatePrefs(_ transform: (inout AppPreferences) -> Void) {
        var next = prefs
        transform(&next)
        prefs = next
        LFColor.useSystemAccent = (next.accentStyle == "system")
        persistPrefs()
        speech.preferredVoice = NeuralSpeechVoice(rawValue: next.neuralVoice) ?? .heart
        let mode = TranslationEngineMode.fromStored(next.translationEngine)
        translationService.preferredEngine = mode
        activeResultTab = mode
        notifyPrefsChanged()
        refreshTrialState()
        showOnboarding = !next.onboardingCompleted
    }

    var fontScale: CGFloat {
        CGFloat(prefs.fontScaleMultiplier)
    }

    var todayRemainingCount: Int {
        stats.dueReview + stats.newAvailable
    }

    private func applyInitialHomeSection() {
        switch prefs.defaultHomeSection {
        case "today":
            section = .today
        case "auto":
            section = todayRemainingCount > 0 ? .today : .translate
        default:
            section = .translate
        }
    }

    // MARK: AI Coordination

    func setAIProvider(_ provider: AIProviderKind) {
        updatePrefs {
            $0.aiProvider = provider.rawValue
            $0.aiBaseURL = provider.defaultBaseURL
            $0.aiModel = provider == .embedded ? ai.localModelManager.activeDisplayName : provider.defaultModel
        }
        ai.testStatus = nil
        ai.testSucceeded = nil
        ai.modelDiscoveryStatus = nil
        if provider == .embedded {
            ai.localModels = []
            ai.localModelManager.refresh()
        } else if provider == .ollama {
            Task {
                await ai.discoverLocalModels(prefs: prefs) { [weak self] model in
                    self?.updatePrefs { $0.aiModel = model }
                }
            }
        } else {
            ai.localModels = []
        }
    }

    func presentAIAssistant(task: AITaskType, input: String, context: String = "") {
        ai.prepare(task: task, input: input, context: context)
        showAIAssistant = true
        // 点击 AI 讲解/深度讲解后直接开始生成（已配置引擎时）；未就绪仅展示一行设置引导。
        guard ai.isReady(prefs: prefs) else { return }
        ai.requestRun(prefs: prefs, userStore: userStore)
    }

    func clearAICache() async {
        guard let userStore else { return }
        do {
            let count = try await userStore.clearAICache()
            showToast(count > 0 ? "已清空 \(count) 条 AI 本地缓存" : "暂无 AI 缓存")
        } catch {
            showToast("清空 AI 缓存失败")
        }
    }

    func appendAIOutputToSelectedVocabNote() async {
        let text = ai.output.trimmed
        guard !text.isEmpty, let item = selectedVocab else {
            showToast("请先在生词本选中一个词条")
            return
        }
        let prefix = item.customNote.trimmed
        let merged = prefix.isEmpty ? "[AI 笔记]\n\(text)" : "\(prefix)\n\n[AI 笔记]\n\(text)"
        await updateNoteForSelected(merged)
        showToast("已将 AI 内容追加到「\(item.word)」备注")
    }

    func openSettings(category: SettingsCategory = .general, highlight: String? = nil) {
        refreshTrialState()
        settingsCategory = category
        settingsHighlightTerm = highlight
        showSettings = true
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
        await refreshSavedSentences()
        await refreshDictionarySources()
        await refreshTranslationHistory()
        await refreshRecentLookups()
    }

    func refreshStats() async {
        guard let userStore else { return }
        do {
            stats = try await userStore.stats(now: Date(), config: prefs.schedulerConfig)
        } catch {
            showToast("读取统计失败：\(error.localizedDescription)")
        }
    }

    /// 懒加载重型图表数据（趋势、364 天热力图、评分/状态/来源/错词分布），仅在「今日」与「统计」页按需触发。
    func refreshAnalytics() async {
        guard let userStore else { return }
        do {
            let boundary = prefs.schedulerConfig.dayBoundaryHour
            let rangeDays = statsRangeDays ?? 90
            async let statsTask = userStore.stats(now: Date(), config: prefs.schedulerConfig)
            async let dailyTask = userStore.dailyReviewPoints(days: rangeDays, now: Date(), dayBoundaryHour: boundary)
            async let heatTask = userStore.dailyReviewPoints(days: 364, now: Date(), dayBoundaryHour: boundary)
            async let extTask = userStore.fetchExtendedStats(days: statsRangeDays, now: Date(), dayBoundaryHour: boundary)
            stats = try await statsTask
            dailyPoints = try await dailyTask
            heatmapPoints = try await heatTask
            extendedStats = try await extTask
        } catch {
            showToast("读取分析数据失败：\(error.localizedDescription)")
        }
    }

    func refreshSavedSentences() async {
        guard let userStore else { return }
        do {
            savedSentences = try await userStore.fetchSavedSentences(search: savedSentencesSearch, limit: 200)
        } catch {
            savedSentences = []
        }
    }

    func deleteSavedSentenceWithUndo(id: String) async {
        guard let userStore else { return }
        do {
            try await userStore.deleteSavedSentence(id: id, now: Date())
            await refreshSavedSentences()
            showToast("已删除收藏句子", actionTitle: "撤销", duration: 5.0) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, let store = self.userStore else { return }
                    try? await store.restoreSavedSentence(id: id, now: Date())
                    await self.refreshSavedSentences()
                    self.showToast("已恢复收藏句子")
                }
            }
        } catch {
            showToast("删除失败")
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

    // MARK: Translate center

    var translateEntry: WordEntry? { translateLookup?.entry }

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

    // MARK: Accessibility

    func requestAccessibilityPermission() {
        _ = AccessibilityPermission.requestPrompt()
        let trusted = AccessibilityPermission.isTrusted
        settingsAccessibilityTrusted = trusted
        if trusted {
            showToast("辅助功能已授权")
            return
        }
        showToast("已发起授权请求；如未弹出系统窗口，将自动打开系统设置")
        startAccessibilityPolling()
        Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            if !AccessibilityPermission.isTrusted {
                AccessibilityPermission.openSystemSettings()
            }
        }
    }

    private func startAccessibilityPolling() {
        accessibilityPollTask?.cancel()
        accessibilityPollTask = Task { [weak self] in
            for _ in 0..<120 {
                if Task.isCancelled { return }
                try? await Task.sleep(nanoseconds: 500_000_000)
                if Task.isCancelled { return }
                guard let self else { return }
                if AccessibilityPermission.isTrusted {
                    self.settingsAccessibilityTrusted = true
                    self.showToast("辅助功能授权已生效")
                    self.accessibilityPollTask = nil
                    return
                }
            }
        }
    }

    func refreshAccessibilityStatus() {
        let trusted = AccessibilityPermission.isTrusted
        let wasTrusted = settingsAccessibilityTrusted
        settingsAccessibilityTrusted = trusted
        if trusted && !wasTrusted {
            showToast("辅助功能授权已生效")
        }
        if trusted {
            accessibilityPollTask?.cancel()
            accessibilityPollTask = nil
        }
    }

    func openAccessibilitySettings() {
        AccessibilityPermission.openSystemSettings()
        if !AccessibilityPermission.isTrusted {
            startAccessibilityPolling()
        }
    }

    // MARK: Toast (Single Source of Truth; timer managed by LFToastOverlay)

    func showToast(_ message: String, actionTitle: String? = nil, duration: TimeInterval? = nil, action: (() -> Void)? = nil) {
        let resolvedDuration = duration ?? (actionTitle != nil ? 5.0 : 2.5)
        toastItem = LFToastItem(message: message, actionTitle: actionTitle, duration: resolvedDuration, action: action)
    }

    func dismissToast() {
        toastItem = nil
    }

    // MARK: Review

    func beginReview(mode: ReviewMode? = nil) async {
        guard let store = userStore else { return }
        configureReviewSession(store: store)
        reviewSession.mode = mode ?? prefs.reviewMode
        await reviewSession.start(newSession: true)
    }

    func beginSingleWordReview(vocabID: String) async {
        guard let store = userStore else { return }
        configureReviewSession(store: store)
        reviewSession.mode = prefs.reviewMode
        if let card = try? await store.fetchSingleDueCard(vocabID: vocabID, now: Date()) {
            section = .learning
            await reviewSession.startSingle(card: card)
        } else {
            showToast("未找到该词条的复习卡片")
        }
    }

    private func configureReviewSession(store: UserStore) {
        reviewSession.configure(
            store: store,
            configProvider: { [weak self] in self?.prefs.schedulerConfig ?? SchedulerConfig() },
            entryProvider: { [weak self] word in
                guard let dictionary = self?.dictionaryStore else { return nil }
                return await dictionary.lookup(word).entry
            },
            glossProvider: { [weak self] words in
                guard let dictionary = self?.dictionaryStore else { return [:] }
                return await dictionary.glosses(for: words)
            }
        )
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
