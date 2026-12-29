import Foundation
import SwiftUI
import LexiFlowCore

extension Notification.Name {
    static let lexiflowFocusGlobalSearch = Notification.Name("lexiflowFocusGlobalSearch")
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
}
