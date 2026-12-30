import Foundation
import SwiftUI
import Combine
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

    // MARK: AI BYOK
    @Published var showAIAssistant = false
    @Published var aiTask: AITaskType = .explainContext
    @Published var aiInput = ""
    @Published var aiContext = ""
    @Published var aiOutput = ""
    @Published var aiIsStreaming = false
    @Published var aiError: String?
    @Published var aiLastUsedCache = false
    @Published var aiTestStatus: String?
    @Published var aiKeyStored = false
    @Published var aiKeyInput = ""
    @Published var aiLocalModels: [String] = []
    @Published var aiModelDiscoveryStatus: String?
    let aiKeychain = KeychainStore(service: "com.lexiflow.app.ai")
    var aiTaskHandle: Task<Void, Never>?

    // MARK: Vocabulary
    @Published var vocab: [VocabItem] = []
    @Published var vocabSearch = ""
    @Published var vocabFilter: VocabFilter = .active
    @Published var selectedVocabID: String?
    @Published var selectedVocab: VocabItem?
    @Published var selectedContexts: [VocabContext] = []
    @Published var selectedEntry: WordEntry?
    @Published var selectedSystemDefinition: String?
    @Published var selectedRelationGlosses: [String: String] = [:]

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
    @Published var translateRelationGlosses: [String: String] = [:]
    @Published var translateUserExamples: [WordExample] = []
    @Published var translateBackStack: [TranslateNavigationSnapshot] = []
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
        aiKeyStored = !((aiKeychain.read() ?? "").trimmed.isEmpty)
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
        modelAssets.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
        reviewSession.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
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
            reviewSession.configure(
                store: opened.0,
                configProvider: { [weak self] in self?.prefs.schedulerConfig ?? SchedulerConfig() },
                entryProvider: { word in await opened.1.lookup(word).entry },
                glossProvider: { words in await opened.1.glosses(for: words) }
            )
            isReady = true
            await refreshAll()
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
        persistPrefs()
        speech.preferredVoice = NeuralSpeechVoice(rawValue: next.neuralVoice) ?? .heart
        notifyPrefsChanged()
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
        await refreshRecentLookups()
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

    // MARK: Toast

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
