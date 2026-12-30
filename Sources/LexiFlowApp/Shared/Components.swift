import SwiftUI
import LexiFlowCore

struct POSBadge: View {
    let pos: String?
    var body: some View {
        LFBadge(style: .pos(pos))
    }
}

struct MetaChip: View {
    let text: String
    var tint: Color = LFColor.textSecondary
    var softBackground: Color? = nil
    @Environment(\.lfFontScale) private var scale

    var body: some View {
        Text(text)
            .font(LFFont.caption(scale: scale, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(softBackground ?? LFColor.fill)
            .clipShape(Capsule())
    }
}

struct SourceBadge: View {
    let source: DictionarySourceInfo
    var body: some View {
        MetaChip(text: source.name, tint: LFColor.textTertiary)
            .accessibilityLabel("来源 \(source.name)，许可 \(source.license)")
    }
}

struct DefinitionListView: View {
    let groups: [DefinitionGroup]
    var compact: Bool = false
    var maxSensesPerGroup: Int = 8
    var serif: Bool = false
    @Environment(\.lfFontScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? LFSpacing.sm : LFSpacing.md) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: compact ? 4 : 6) {
                    HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                        POSBadge(pos: group.pos)
                            .frame(width: compact ? 40 : 44, alignment: .leading)
                        if let first = group.senses.first {
                            Text(first)
                                .font(compact ? LFFont.callout(scale: scale, weight: .medium) : LFFont.body(scale: scale, weight: .medium, serif: serif))
                                .foregroundStyle(LFColor.textPrimary)
                                .lfBodyLineSpacing()
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                    if group.senses.count > 1 {
                        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
                            ForEach(Array(group.senses.dropFirst().prefix(maxSensesPerGroup - 1).enumerated()), id: \.offset) { index, sense in
                                HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                                    Text("\(index + 2).")
                                        .font(LFFont.caption(scale: scale, weight: .medium).monospacedDigit())
                                        .foregroundStyle(LFColor.textTertiary)
                                        .frame(width: compact ? 40 : 44, alignment: .trailing)
                                    Text(sense)
                                        .font(compact ? LFFont.callout(scale: scale) : LFFont.body(scale: scale, weight: .regular, serif: serif))
                                        .foregroundStyle(LFColor.textPrimary)
                                        .lfBodyLineSpacing()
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
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        LFInlineError(message: message, isWarning: true, actionTitle: actionTitle, action: action)
    }
}

struct EmptyStateView: View {
    let systemImage: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        LFEmptyState(systemImage: systemImage, title: title, message: message, actionTitle: actionTitle, action: action)
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let systemImage: String
    var tint: Color = LFColor.accent
    var caption: String? = nil
    var captionTint: Color? = nil

    @Environment(\.lfFontScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(tint)
                Text(title)
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                Spacer(minLength: 0)
            }
            Text(value)
                .font(LFFont.stat(scale: scale))
                .foregroundStyle(LFColor.textPrimary)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            if let caption {
                Text(caption)
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(captionTint ?? LFColor.textTertiary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e1)
        .accessibilityElement(children: .combine)
    }
}

struct WordRootsView: View {
    let roots: [RootAffix]
    var compact: Bool = false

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

    var body: some View {
        LFRootFormula(roots: roots, compact: compact)
    }
}

struct WordRelationsView: View {
    let relations: [WordRelation]
    var compact: Bool = false
    var glosses: [String: String] = [:]
    var onSelect: ((String) -> Void)? = nil

    var body: some View {
        LFRelationGrid(relations: relations, glosses: glosses, compact: compact, onSelect: onSelect)
    }
}

struct SectionTitle: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        LFSectionHeader(title: title, subtitle: subtitle)
    }
}

struct WordHeaderView: View {
    let entry: WordEntry
    let sources: [DictionarySourceInfo]
    @Environment(\.lfFontScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                Text(entry.word)
                    .font(LFFont.wordHero(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
                SourceBadge(source: entry.source)
            }
            HStack(spacing: LFSpacing.md) {
                if let us = entry.phoneticUS, !us.isEmpty {
                    Label("/\(us)/", systemImage: "speaker.wave.2")
                        .font(LFFont.phonetic(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
                if let uk = entry.phoneticUK, !uk.isEmpty, uk != entry.phoneticUS {
                    Text("UK /\(uk)/")
                        .font(LFFont.phonetic(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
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
