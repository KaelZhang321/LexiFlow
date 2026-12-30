import Foundation
import LexiFlowCore

/// WordStudyPanel 预计算快照：
/// 将正则解析释义、词根词缀拆解、语法提示、词形变化解析从 `body` 渲染路径中剥离，
/// 仅在 `entry.normalizedWord` 变化时计算一次，确保下拉滚动与局部交互 0 重复计算。
struct WordStudySnapshot: Equatable {
    let normalizedWord: String
    let groups: [DefinitionGroup]
    let englishGroups: [DefinitionGroup]
    let roots: [RootAffix]
    let grammarNotes: [GrammarNote]
    let formItems: [(label: String, value: String)]

    static func == (lhs: WordStudySnapshot, rhs: WordStudySnapshot) -> Bool {
        lhs.normalizedWord == rhs.normalizedWord
            && lhs.groups.count == rhs.groups.count
            && lhs.englishGroups.count == rhs.englishGroups.count
            && lhs.roots == rhs.roots
            && lhs.grammarNotes == rhs.grammarNotes
            && lhs.formItems.count == rhs.formItems.count
    }

    static func build(for entry: WordEntry) -> WordStudySnapshot {
        let formLabels: [String: String] = [
            "p": "过去式", "d": "过去分词", "i": "现在分词", "3": "第三人称单数",
            "s": "复数", "r": "比较级", "t": "最高级", "0": "原形"
        ]
        let forms: [(String, String)] = (entry.exchangeRaw ?? "")
            .split(separator: "/")
            .compactMap { part in
                let pieces = part.split(separator: ":", maxSplits: 1).map(String.init)
                guard pieces.count == 2, let label = formLabels[pieces[0]], !pieces[1].isEmpty else { return nil }
                return (label, pieces[1])
            }
        return WordStudySnapshot(
            normalizedWord: entry.normalizedWord,
            groups: DictionaryDefinitionFormatter.parseChinese(entry.definitionZH ?? ""),
            englishGroups: DictionaryDefinitionFormatter.parseEnglish(entry.definitionEN ?? ""),
            roots: LFRootFormula.merged(dictionaryRoots: entry.dictionaryRoots, word: entry.word),
            grammarNotes: GrammarAdvisor.notes(for: entry),
            formItems: forms
        )
    }
}
