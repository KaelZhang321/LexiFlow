import Foundation
import AppKit
import UniformTypeIdentifiers
import SwiftUI
import LexiFlowCore

extension Notification.Name {
    static let lexiflowFocusGlobalSearch = Notification.Name("lexiflowFocusGlobalSearch")
    static let lexiflowPrefsChanged = Notification.Name("lexiflowPrefsChanged")
    static let lexiflowHotKeysChanged = Notification.Name("lexiflowHotKeysChanged")
    static let lexiflowToggleSidebar = Notification.Name("lexiflowToggleSidebar")
}

struct TranslateNavigationSnapshot: Equatable {
    let input: String
    let output: String
    let pair: LanguagePair
}

@MainActor
extension AppModel {
    var preferredColorScheme: ColorScheme? {
        switch prefs.appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    func refreshRecentLookups() async {
        guard let userStore else { return }
        do {
            recentLookups = try await userStore.recentLookupQueries(limit: 8)
        } catch {
            recentLookups = []
        }
    }

    func searchGlobal(_ query: String) {
        globalSearchText = query
        globalSearchTask?.cancel()
        let trimmed = query.trimmed
        guard !trimmed.isEmpty else {
            globalSearchResults = []
            return
        }
        globalSearchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled, let self, let store = self.dictionaryStore else { return }
            let results = await store.search(trimmed, limit: 6)
            guard !Task.isCancelled, self.globalSearchText.trimmed == trimmed else { return }
            self.globalSearchResults = results
        }
    }

    func selectGlobalWord(_ word: String) {
        globalSearchTask?.cancel()
        globalSearchText = ""
        globalSearchResults = []
        section = .translate
        translateInput = word
        translateCurrent()
    }

    func submitGlobalSearch() {
        let trimmed = globalSearchText.trimmed
        guard !trimmed.isEmpty else { return }
        if PanelViewModel.isWordLike(trimmed), let first = globalSearchResults.first {
            selectGlobalWord(first.word)
        } else {
            selectGlobalWord(trimmed)
        }
    }

    func openRecentLookup(_ word: String) {
        section = .translate
        translateInput = word
        translateCurrent()
    }
    func lookupRelatedWord(_ word: String) {
        let current = translateInput.trimmed
        if !current.isEmpty && current.lowercased() != word.lowercased() {
            if translateBackStack.last?.input != translateInput {
                translateBackStack.append(TranslateNavigationSnapshot(input: translateInput, output: translateOutput, pair: translatePair))
                if translateBackStack.count > 12 { translateBackStack.removeFirst() }
            }
            translateForwardStack.removeAll()
        }
        section = .translate
        translateInput = word
        translateCurrent()
    }

    func goBackInTranslate() {
        guard let previous = translateBackStack.popLast() else { return }
        if !translateInput.trimmed.isEmpty {
            translateForwardStack.append(TranslateNavigationSnapshot(input: translateInput, output: translateOutput, pair: translatePair))
            if translateForwardStack.count > 12 { translateForwardStack.removeFirst() }
        }
        section = .translate
        translateInput = previous.input
        translatePair = previous.pair
        translateOutput = ""
        translateCurrent()
    }

    func goForwardInTranslate() {
        guard let next = translateForwardStack.popLast() else { return }
        if !translateInput.trimmed.isEmpty {
            translateBackStack.append(TranslateNavigationSnapshot(input: translateInput, output: translateOutput, pair: translatePair))
            if translateBackStack.count > 12 { translateBackStack.removeFirst() }
        }
        section = .translate
        translateInput = next.input
        translatePair = next.pair
        translateOutput = ""
        translateCurrent()
    }

    func saveExampleSentence(_ example: WordExample) async {
        guard let userStore else { return }
        do {
            _ = try await userStore.saveSentence(
                text: example.en,
                translation: example.zh.isEmpty ? nil : example.zh,
                sourceApp: "词典例句",
                now: Date()
            )
            await refreshSavedSentences()
            showToast("已收藏例句", actionTitle: "查看") { [weak self] in
                self?.section = .savedSentences
            }
        } catch {
            showToast("收藏例句失败")
        }
    }

    func loadDictionaryDetailGlosses(for entry: WordEntry?) {
        guard let entry, let dictionaryStore else {
            dictionarySelectedGlosses = [:]
            return
        }
        let words = entry.relations.filter { $0.type == .synonym || $0.type == .antonym }.map(\.word)
        guard !words.isEmpty else {
            dictionarySelectedGlosses = [:]
            return
        }
        Task { [weak self] in
            let glosses = await dictionaryStore.glosses(for: words)
            if self?.dictionarySelectedEntry?.id == entry.id {
                self?.dictionarySelectedGlosses = glosses
            }
        }
    }

    func setCustomHotKey(id: String, hotKey: CustomHotKey?) {
        updatePrefs {
            if let hotKey {
                $0.customHotKeys[id] = hotKey
            } else {
                $0.customHotKeys.removeValue(forKey: id)
            }
        }
        NotificationCenter.default.post(name: .lexiflowHotKeysChanged, object: nil)
        showToast(hotKey == nil ? "已恢复默认快捷键" : "已更新快捷键为 \(HotKeyFormatter.format(hotKey!))")
    }

    func setDoubleClickLookup(enabled: Bool) {
        if enabled && !AccessibilityPermission.isTrusted {
            requestAccessibilityPermission()
        }
        updatePrefs { $0.doubleClickLookupEnabled = enabled }
        let toggleHK = HotKeyFormatter.format(HotKeyRegistry.effective(for: "doubleClick", prefs: prefs))
        showToast(enabled ? "划词/双击取词已开启（\(toggleHK) 可切换）" : "划词/双击取词已关闭（\(toggleHK) 可重新开启）")
    }

    func displayName(for bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
           let bundle = Bundle(url: url),
           let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String,
           !name.isEmpty {
            return name
        }
        return bundleID
    }

    func addDoubleClickExclusion(bundleID: String) {
        let id = bundleID.trimmed
        guard !id.isEmpty else { return }
        if id == Bundle.main.bundleIdentifier {
            showToast("无需排除 LexiFlow 自身")
            return
        }
        if !prefs.doubleClickExcludedBundleIDs.contains(where: { $0.caseInsensitiveCompare(id) == .orderedSame }) {
            updatePrefs { $0.doubleClickExcludedBundleIDs.append(id) }
            showToast("已排除 \(displayName(for: id))")
        }
    }

    func removeDoubleClickExclusion(_ bundleID: String) {
        updatePrefs {
            $0.doubleClickExcludedBundleIDs.removeAll { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
        }
        showToast("已移除排除：\(displayName(for: bundleID))")
    }

    func addFrontmostApplicationToDoubleClickExclusions() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundleID = app.bundleIdentifier,
              bundleID != Bundle.main.bundleIdentifier else {
            showToast("当前前台没有可排除的其他应用")
            return
        }
        addDoubleClickExclusion(bundleID: bundleID)
    }

    func addApplicationToDoubleClickExclusions() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "排除"
        panel.message = "选择不希望双击取词生效的应用"
        if panel.runModal() == .OK, let url = panel.url, let bundleID = Bundle(url: url)?.bundleIdentifier {
            addDoubleClickExclusion(bundleID: bundleID)
        }
    }


    func translateExampleText(_ text: String) async -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        do {
            let result = try await translationService.translate(text: trimmed, source: "en", target: "zh-Hans", wasCleaned: false)
            return result.text
        } catch {
            return nil
        }
    }
    func setDailyReminder(enabled: Bool) async {
        let granted = await reminderService.scheduleDailyReminder(enabled: enabled, dueCount: stats.dueReview)
        updatePrefs { $0.dailyReminderEnabled = enabled && granted }
        if enabled && !granted {
            showToast("未获得通知权限，请在系统设置中允许 LexiFlow 通知")
        } else {
            showToast(enabled ? "已开启每日 20:00 复习提醒" : "已关闭每日复习提醒")
        }
    }

    func importExternalExamples() async {
        guard let userStore else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowsOtherFileTypes = true
        panel.allowedContentTypes = [
            .commaSeparatedText,
            .tabSeparatedText,
            .plainText,
            UTType(filenameExtension: "apkg") ?? .data
        ]
        panel.message = "选择 Anki 牌组（.apkg）或 CSV / TSV 例句文件"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let parsed = try await Task.detached(priority: .userInitiated) {
                try ExternalExampleParser.parseFile(url: url)
            }.value
            let inserted = try await userStore.saveExternalExamples(parsed.seeds, packName: parsed.name, now: Date())
            showToast(inserted > 0 ? "已导入 \(inserted) 条例句（\(parsed.name)）" : "没有新的例句（可能已存在）")
            let word = translateInput.trimmed
            if !word.isEmpty {
                translateUserExamples = (try? await userStore.userExamples(for: word.normalizedWordKey)) ?? []
            }
        } catch {
            showToast("导入失败：\(error.localizedDescription)")
        }
    }

    func clearExternalExamples() async {
        guard let userStore else { return }
        do {
            let count = try await userStore.clearExternalExamples()
            translateUserExamples = []
            showToast("已清空 \(count) 条导入例句")
        } catch {
            showToast("清空导入例句失败")
        }
    }

}
