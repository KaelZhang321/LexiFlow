import Foundation
import SwiftUI
import LexiFlowCore

extension Notification.Name {
    static let lexiflowFocusGlobalSearch = Notification.Name("lexiflowFocusGlobalSearch")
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
        }
        section = .translate
        translateInput = word
        translateCurrent()
    }

    func goBackInTranslate() {
        guard let previous = translateBackStack.popLast() else { return }
        section = .translate
        translateInput = previous.input
        translatePair = previous.pair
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
            showToast("已收藏例句")
        } catch {
            showToast("收藏例句失败")
        }
    }

}
