import Foundation
import SwiftUI
import LexiFlowCore

extension AppModel {
    func refreshVocab() async {
        guard let userStore else { return }
        do {
            let search = vocabSearch
            let filter = vocabFilter
            var items = try await userStore.fetchVocab(search: search, filter: filter, limit: 500)
            let meta = (try? await userStore.fetchVocabCardMeta()) ?? [:]
            let counts = (try? await userStore.fetchFilterCounts(now: Date(), dayBoundaryHour: prefs.schedulerConfig.dayBoundaryHour)) ?? [:]
            let tags = (try? await userStore.fetchAllTags()) ?? []
            vocabCardMeta = meta
            vocabFilterCounts = counts
            allTags = tags

            if let activeTag = vocabSelectedTag, !activeTag.isEmpty {
                items = items.filter { item in
                    item.tags.contains(where: { $0.caseInsensitiveCompare(activeTag) == .orderedSame })
                }
            }
            items = sortedVocab(items, meta: meta)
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

    func applyVocabSort() {
        vocab = sortedVocab(vocab, meta: vocabCardMeta)
    }

    private func sortedVocab(_ items: [VocabItem], meta: [String: VocabCardMeta]) -> [VocabItem] {
        switch vocabSort {
        case .recentAdded:
            return items.sorted { $0.createdAt > $1.createdAt }
        case .alphabetical:
            return items.sorted { $0.word.localizedCaseInsensitiveCompare($1.word) == .orderedAscending }
        case .lookupCount:
            return items.sorted { $0.lookupCount != $1.lookupCount ? $0.lookupCount > $1.lookupCount : $0.createdAt > $1.createdAt }
        case .nextDue:
            return items.sorted {
                let d0 = meta[$0.id]?.dueAt ?? Date.distantFuture
                let d1 = meta[$1.id]?.dueAt ?? Date.distantFuture
                return d0 < d1
            }
        case .strength:
            return items.sorted {
                let s0 = meta[$0.id]?.stability ?? 0
                let s1 = meta[$1.id]?.stability ?? 0
                return s0 != s1 ? s0 < s1 : $0.createdAt > $1.createdAt
            }
        }
    }

    func selectVocab(_ id: String?) {
        selectedVocabID = id
        if let id {
            Task { await loadVocabDetail(id: id) }
        } else {
            selectedVocab = nil
            selectedContexts = []
            selectedReviewLogs = []
            selectedEntry = nil
            selectedSystemDefinition = nil
            selectedRelationGlosses = [:]
            selectedUserExamples = []
        }
    }

    private func loadVocabDetail(id: String) async {
        guard let userStore, let dictionaryStore else { return }
        do {
            let item = try await userStore.fetchVocabItem(id: id)
            let contexts = try await userStore.contexts(for: id)
            let logs = (try? await userStore.fetchReviewLogs(for: id, limit: 50)) ?? []
            guard selectedVocabID == id else { return }
            selectedVocab = item
            selectedContexts = contexts
            selectedReviewLogs = logs
            if let item {
                let outcome = await dictionaryStore.lookup(item.lemma)
                let relationWords = (outcome.entry?.relations ?? [])
                    .filter { $0.type == .synonym || $0.type == .antonym }
                    .map(\.word)
                let glosses = relationWords.isEmpty ? [:] : await dictionaryStore.glosses(for: relationWords)
                let exampleKey = outcome.entry?.normalizedWord ?? item.lemma.normalizedWordKey
                let examples = (try? await userStore.userExamples(for: exampleKey)) ?? []
                if selectedVocabID == id {
                    selectedEntry = outcome.entry
                    selectedSystemDefinition = outcome.systemDefinition
                    selectedRelationGlosses = glosses
                    selectedUserExamples = examples
                }
            } else if selectedVocabID == id {
                selectedEntry = nil
                selectedSystemDefinition = nil
                selectedRelationGlosses = [:]
                selectedUserExamples = []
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
        guard let id = selectedVocabID else { return }
        await archiveVocabWithUndo(id: id, archived: archived)
    }

    func archiveVocabWithUndo(id: String, archived: Bool) async {
        guard let userStore else { return }
        do {
            try await userStore.setArchived(vocabID: id, archived: archived, now: Date())
            await refreshVocab()
            await refreshStats()
            showToast(archived ? "已归档词条" : "已取消归档", actionTitle: "撤销", duration: 5.0) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, let store = self.userStore else { return }
                    try? await store.setArchived(vocabID: id, archived: !archived, now: Date())
                    await self.refreshVocab()
                    await self.refreshStats()
                }
            }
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
        guard let id = selectedVocabID else { return }
        await deleteVocabWithUndo(id: id)
    }

    func deleteVocabWithUndo(id: String) async {
        guard let userStore else { return }
        let wordName = vocab.first(where: { $0.id == id })?.word ?? selectedVocab?.word ?? "词条"
        do {
            try await userStore.deleteVocab(vocabID: id, now: Date())
            if selectedVocabID == id {
                selectedVocabID = nil
                selectedVocab = nil
                selectedContexts = []
                selectedReviewLogs = []
            }
            await refreshVocab()
            await refreshStats()
            showToast("已删除「\(wordName)」", actionTitle: "撤销", duration: 5.0) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, let store = self.userStore else { return }
                    try? await store.restoreVocab(vocabID: id, now: Date())
                    await self.refreshVocab()
                    await self.refreshStats()
                    self.selectVocab(id)
                    self.showToast("已恢复「\(wordName)」")
                }
            }
        } catch {
            showToast("删除失败")
        }
    }

    func batchArchiveVocab(ids: [String], archived: Bool) async {
        guard let userStore, !ids.isEmpty else { return }
        do {
            try await userStore.batchSetArchived(vocabIDs: ids, archived: archived, now: Date())
            await refreshVocab()
            await refreshStats()
            showToast("已\(archived ? "归档" : "取消归档") \(ids.count) 个词条", actionTitle: "撤销", duration: 5.0) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, let store = self.userStore else { return }
                    try? await store.batchSetArchived(vocabIDs: ids, archived: !archived, now: Date())
                    await self.refreshVocab()
                    await self.refreshStats()
                }
            }
        } catch {
            showToast("批量归档失败")
        }
    }

    func batchDeleteVocab(ids: [String]) async {
        guard let userStore, !ids.isEmpty else { return }
        do {
            try await userStore.batchDeleteVocab(vocabIDs: ids, now: Date())
            if let sel = selectedVocabID, ids.contains(sel) {
                selectedVocabID = nil
                selectedVocab = nil
                selectedContexts = []
                selectedReviewLogs = []
            }
            await refreshVocab()
            await refreshStats()
            showToast("已删除 \(ids.count) 个词条", actionTitle: "撤销", duration: 5.0) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, let store = self.userStore else { return }
                    try? await store.batchRestoreVocab(vocabIDs: ids, now: Date())
                    await self.refreshVocab()
                    await self.refreshStats()
                }
            }
        } catch {
            showToast("批量删除失败")
        }
    }

    func batchAddTag(ids: [String], tag: String) async {
        let cleaned = tag.trimmed
        guard let userStore, !ids.isEmpty, !cleaned.isEmpty else { return }
        do {
            try await userStore.batchAddTag(vocabIDs: ids, tag: cleaned, now: Date())
            await refreshVocab()
            showToast("已为 \(ids.count) 个词条添加标签「\(cleaned)」")
        } catch {
            showToast("批量添加标签失败")
        }
    }

    func quickCollectWord(entry: WordEntry, context: String? = nil) async {
        guard canAddContent else {
            showToast("试用已到期：已有词条仍可学习和导出")
            return
        }
        guard let userStore else { return }
        do {
            let outcome = try await userStore.collect(CollectRequest(
                word: entry.word,
                lemma: entry.word,
                normalizedLemma: entry.normalizedWord,
                phonetic: entry.phoneticUS ?? entry.phoneticUK,
                context: context,
                sourceApp: "LexiFlow",
                sourceRef: "点词速查",
                now: Date()
            ))
            await refreshVocab()
            await refreshStats()
            showToast(outcome.isNew ? "已加入生词本「\(entry.word)」" : "已更新生词本「\(entry.word)」",
                      actionTitle: outcome.isNew ? "撤销" : "去复习",
                      duration: 5.0) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if outcome.isNew {
                        try? await self.userStore?.deleteVocab(vocabID: outcome.vocabID, now: Date())
                        await self.refreshVocab()
                        await self.refreshStats()
                    } else {
                        self.section = .learning
                        await self.beginReview()
                    }
                }
            }
        } catch {
            showToast("收藏失败：\(error.localizedDescription)")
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
