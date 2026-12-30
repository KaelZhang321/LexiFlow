import Foundation
import SwiftUI
import LexiFlowCore

extension AppModel {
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

    func selectVocab(_ id: String?) {
        selectedVocabID = id
        if let id {
            Task { await loadVocabDetail(id: id) }
        } else {
            selectedVocab = nil
            selectedContexts = []
            selectedEntry = nil
            selectedSystemDefinition = nil
            selectedRelationGlosses = [:]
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
                let relationWords = (outcome.entry?.relations ?? [])
                    .filter { $0.type == .synonym || $0.type == .antonym }
                    .map(\.word)
                let glosses = relationWords.isEmpty ? [:] : await dictionaryStore.glosses(for: relationWords)
                if selectedVocabID == id {
                    selectedEntry = outcome.entry
                    selectedSystemDefinition = outcome.systemDefinition
                    selectedRelationGlosses = glosses
                }
            } else if selectedVocabID == id {
                selectedEntry = nil
                selectedRelationGlosses = [:]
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
}
