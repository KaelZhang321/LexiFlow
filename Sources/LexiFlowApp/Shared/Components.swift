import SwiftUI
import LexiFlowCore

struct POSBadge: View {
    let pos: String?

    var body: some View {
        Text(displayText)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.posColor(pos))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Theme.posColor(pos).opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private var displayText: String {
        let raw = (pos ?? "").trimmed
        return raw.isEmpty ? "释义" : raw
    }
}

struct MetaChip: View {
    let text: String
    var tint: Color = Theme.textSecondary

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Theme.fill.opacity(0.8))
            .clipShape(Capsule())
    }
}

struct SourceBadge: View {
    let source: DictionarySourceInfo

    var body: some View {
        MetaChip(text: source.name, tint: Theme.textSecondary)
            .accessibilityLabel("来源 \(source.name)，许可 \(source.license)")
    }
}

struct DefinitionListView: View {
    let groups: [DefinitionGroup]
    var compact: Bool = false
    var maxSensesPerGroup: Int = 8

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 10) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        POSBadge(pos: group.pos)
                        if let first = group.senses.first {
                            Text(first)
                                .font(.system(size: compact ? 13 : 14, weight: .regular))
                                .foregroundStyle(Theme.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                    if group.senses.count > 1 {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(group.senses.dropFirst().prefix(maxSensesPerGroup - 1).enumerated()), id: \.offset) { index, sense in
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text("\(index + 2).")
                                        .font(.system(size: compact ? 12 : 13, design: .monospaced))
                                        .foregroundStyle(Theme.textTertiary)
                                        .frame(width: 18, alignment: .trailing)
                                    Text(sense)
                                        .font(.system(size: compact ? 13 : 14))
                                        .foregroundStyle(Theme.textPrimary)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

struct ErrorBanner: View {
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.warning)
                .font(.system(size: 13))
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(GhostButtonStyle())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.warning.opacity(0.13))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct EmptyStateView: View {
    let systemImage: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Theme.accentSoft)
                    .frame(width: 64, height: 64)
                Image(systemName: systemImage)
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(Theme.accent)
            }
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let systemImage: String
    var tint: Color = Theme.accent
    var caption: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 0)
            }
            Text(value)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let caption {
                Text(caption)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground(padding: 14, cornerRadius: 12)
        .accessibilityElement(children: .combine)
    }
}

struct WordRootsView: View {
    let roots: [RootAffix]
    var compact: Bool = false

    /// 合并词典内置词根与本地规则分析结果（去重；已有词根数据时忽略兜底提示）。
    static func merged(dictionaryRoots: [RootAffix], word: String) -> [RootAffix] {
        var result = dictionaryRoots
        for item in WordRootAnalyzer.analyze(word: word) {
            if item.kind == .note, !result.isEmpty { continue }
            if !result.contains(where: { $0.kind == item.kind && $0.text.lowercased() == item.text.lowercased() }) {
                result.append(item)
            }
        }
        return result
    }

    private func rootColor(_ kind: RootAffix.Kind) -> Color {
        switch kind {
        case .prefix: return Theme.accent
        case .root: return Theme.posColor("v.")
        case .suffix: return Theme.posColor("adj.")
        case .note: return Theme.textSecondary
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            ForEach(roots, id: \.id) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.kind.label)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(rootColor(item.kind))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(rootColor(item.kind).opacity(0.13))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    Text(item.text)
                        .font(.system(size: compact ? 12.5 : 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.textPrimary)
                    Text(item.meaning)
                        .font(.system(size: compact ? 12 : 12.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

struct WordRelationsView: View {
    let relations: [WordRelation]
    var compact: Bool = false
    var glosses: [String: String] = [:]
    var onSelect: ((String) -> Void)? = nil

    private var synonyms: [String] {
        uniqueWords(for: .synonym)
    }

    private var antonyms: [String] {
        uniqueWords(for: .antonym)
    }

    private func uniqueWords(for type: WordRelation.RelationType) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for relation in relations where relation.type == type {
            let word = relation.word.trimmed
            let key = word.lowercased()
            guard !word.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            result.append(word)
        }
        return result
    }

    var body: some View {
        if synonyms.isEmpty && antonyms.isEmpty {
            Text("暂无近义词 / 反义词数据")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textTertiary)
        } else {
            VStack(alignment: .leading, spacing: compact ? 8 : 10) {
                if !synonyms.isEmpty {
                    relationRow(title: "近义词", words: synonyms, tint: Theme.success)
                }
                if !antonyms.isEmpty {
                    relationRow(title: "反义词", words: antonyms, tint: Theme.danger)
                }
            }
        }
    }

    @ViewBuilder
    private func relationRow(title: String, words: [String], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
                ForEach(words, id: \.self) { word in
                    if let onSelect {
                        Button { onSelect(word) } label: {
                            chip(word: word, tint: tint)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("查询 \(word)")
                    } else {
                        chip(word: word, tint: tint)
                    }
                }
            }
        }
    }

    private func gloss(for word: String) -> String {
        let value = glosses[word] ?? glosses[word.lowercased()] ?? ""
        return value.trimmed
    }

    private func chip(word: String, tint: Color) -> some View {
        let meaning = gloss(for: word)
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(word)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            if !meaning.isEmpty {
                Text(meaning)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.11))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .help(meaning.isEmpty ? word : "\(word)：\(meaning)")
    }
}

struct SectionTitle: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }
}

struct WordHeaderView: View {
    let entry: WordEntry
    let sources: [DictionarySourceInfo]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(entry.word)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
                SourceBadge(source: entry.source)
            }
            HStack(spacing: 10) {
                if let us = entry.phoneticUS, !us.isEmpty {
                    Label(us, systemImage: "speaker.wave.2")
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                }
                if let uk = entry.phoneticUK, !uk.isEmpty, uk != entry.phoneticUS {
                    Text("UK \(uk)")
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            if !tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(tags, id: \.self) { tag in
                            MetaChip(text: tag)
                        }
                    }
                }
            }
        }
    }

    private var tags: [String] {
        var result: [String] = []
        if entry.oxford3000 { result.append("Oxford 3000") }
        if let collins = entry.collinsLevel, collins > 0 { result.append("Collins \(collins)★") }
        result.append(contentsOf: entry.examTags.map { $0.uppercased() })
        if let bnc = entry.bncRank { result.append("BNC \(bnc)") }
        if let frq = entry.frqRank { result.append("COCA \(frq)") }
        return result
    }
}
