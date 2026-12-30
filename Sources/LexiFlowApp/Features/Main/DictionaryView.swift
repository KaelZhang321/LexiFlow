import SwiftUI
import LexiFlowCore

struct DictionaryView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var filter: DictFilter = .all
    @State private var hoveredID: String?

    enum DictFilter: String, CaseIterable, Identifiable {
        case all, exam, oxford3000, collected, uncollected
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: return "全部"
            case .exam: return "考试词"
            case .oxford3000: return "Oxford 3000"
            case .collected: return "已收藏"
            case .uncollected: return "未收藏"
            }
        }
    }

    private var collectedKeys: Set<String> {
        Set(appModel.vocab.map(\.normalizedLemma))
    }

    private var filteredResults: [WordEntry] {
        let collected = collectedKeys
        return appModel.dictionaryResults.filter { entry in
            switch filter {
            case .all: return true
            case .exam: return !entry.examTags.isEmpty
            case .oxford3000: return entry.oxford3000
            case .collected: return collected.contains(entry.normalizedWord)
            case .uncollected: return !collected.contains(entry.normalizedWord)
            }
        }
    }

    private let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)

    var body: some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            // Search & Filter Bar
            HStack(spacing: LFSpacing.md) {
                LFSearchField(
                    text: $appModel.dictionarySearchText,
                    placeholder: "搜索离线词典（单词、前缀或中文释义）…",
                    height: 36,
                    cornerRadius: LFRadius.segmentContainer,
                    onClear: {
                        Task { await appModel.searchDictionary("") }
                    }
                )

                Menu {
                    ForEach(DictFilter.allCases) { item in
                        Button {
                            filter = item
                        } label: {
                            if filter == item {
                                Label(item.title, systemImage: "checkmark")
                            } else {
                                Text(item.title)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 13))
                        Text(filter.title)
                            .font(LFFont.callout(scale: scale, weight: .medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(filter == .all ? LFColor.textPrimary : LFColor.accentSoftText)
                    .padding(.horizontal, LFSpacing.md)
                    .frame(height: 36)
                    .background(filter == .all ? LFColor.surface : LFColor.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.segmentContainer, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: LFRadius.segmentContainer, style: .continuous)
                            .stroke(filter == .all ? LFColor.borderDefault : LFColor.accentBorder, lineWidth: 1)
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("筛选词条")
            }

            HSplitView {
                resultsPane
                detailPane
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, LFSpacing.xxl)
        .padding(.vertical, LFSpacing.xl)
        .background(LFColor.bgWindow)
        .task(id: appModel.dictionarySearchText) {
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            await appModel.searchDictionary(appModel.dictionarySearchText)
            appModel.loadDictionaryDetailGlosses(for: appModel.dictionarySelectedEntry)
        }
        .onChange(of: appModel.dictionarySelectedEntry?.id) { _, _ in
            appModel.loadDictionaryDetailGlosses(for: appModel.dictionarySelectedEntry)
        }
    }

    // MARK: - Left Results / Discovery Pane

    private var resultsPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            if appModel.dictionarySearchText.trimmed.isEmpty {
                emptyBrowsePane
            } else if filteredResults.isEmpty {
                LFEmptyState(
                    systemImage: "magnifyingglass",
                    title: "没有匹配的词条",
                    message: "尝试调整搜索关键词或切换筛选条件。"
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredResults) { entry in
                            let selected = appModel.dictionarySelectedEntry?.id == entry.id
                            let isCollected = collectedKeys.contains(entry.normalizedWord)
                            resultRow(entry: entry, isSelected: selected, isHovered: hoveredID == entry.id, isCollected: isCollected)
                                .onTapGesture {
                                    appModel.dictionarySelectedEntry = entry
                                }
                                .onHover { hovering in
                                    if hovering { hoveredID = entry.id }
                                    else if hoveredID == entry.id { hoveredID = nil }
                                }
                        }
                    }
                    .padding(LFSpacing.sm)
                }
            }

            Divider().overlay(LFColor.borderSubtle)
            HStack {
                Button {
                    appModel.openSettings(category: .about)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 11))
                        Text("已装词典与许可（\(appModel.sources.count)）›")
                            .font(LFFont.caption(scale: scale, weight: .regular))
                    }
                    .foregroundStyle(LFColor.textTertiary)
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .padding(.horizontal, LFSpacing.md)
            .frame(height: 32)
        }
        .frame(minWidth: 270, idealWidth: 320, maxWidth: 400, maxHeight: .infinity, alignment: .top)
        .background(LFColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous)
                .stroke(LFColor.borderSubtle, lineWidth: 1)
        )
    }

    private var emptyBrowsePane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LFSpacing.xl) {
                if !appModel.featuredDictionaryWords.isEmpty {
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        LFOverline(title: "今日推荐词", systemImage: "sparkles", tint: LFColor.accent)
                        VStack(spacing: 2) {
                            ForEach(appModel.featuredDictionaryWords) { entry in
                                let selected = appModel.dictionarySelectedEntry?.id == entry.id
                                resultRow(
                                    entry: entry,
                                    isSelected: selected,
                                    isHovered: hoveredID == entry.id,
                                    isCollected: collectedKeys.contains(entry.normalizedWord)
                                )
                                .onTapGesture {
                                    appModel.dictionarySelectedEntry = entry
                                }
                                .onHover { hovering in
                                    if hovering { hoveredID = entry.id }
                                    else if hoveredID == entry.id { hoveredID = nil }
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    LFOverline(title: "按字母浏览")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                        ForEach(alphabet, id: \.self) { letter in
                            Button {
                                appModel.dictionarySearchText = letter.lowercased()
                            } label: {
                                Text(letter)
                                    .font(LFFont.footnote(scale: scale, weight: .medium))
                                    .foregroundStyle(LFColor.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 28)
                                    .background(LFColor.fill)
                                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("浏览以 \(letter) 开头的单词")
                        }
                    }
                }
            }
            .padding(LFSpacing.lg)
        }
    }

    private func resultRow(entry: WordEntry, isSelected: Bool, isHovered: Bool, isCollected: Bool) -> some View {
        let groups = DictionaryDefinitionFormatter.parseChinese(entry.definitionZH)
        let firstPOS = groups.first?.pos
        let preview = DictionaryDefinitionFormatter.preview(groups, limit: 56)

        return HStack(spacing: LFSpacing.sm) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.word)
                        .font(LFFont.title3(scale: scale))
                        .foregroundStyle(isSelected ? LFColor.accentSoftText : LFColor.textPrimary)
                        .lineLimit(1)
                    if let firstPOS, !firstPOS.isEmpty {
                        LFBadge(style: .pos(firstPOS))
                    }
                }
                Text(preview.isEmpty ? (entry.definitionEN ?? "") : preview)
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if isCollected {
                Image(systemName: "star.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(LFColor.accent)
            }
        }
        .padding(.horizontal, LFSpacing.md)
        .frame(height: LFSpacing.listRowDouble)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                .fill(isSelected ? LFColor.accentSoft : (isHovered ? LFColor.fillHover : .clear))
        )
        .overlay(alignment: .leading) {
            if isSelected {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(LFColor.accent)
                    .frame(width: 3)
                    .padding(.vertical, 8)
            }
        }
        .contentShape(Rectangle())
        .animation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion), value: isSelected)
    }

    // MARK: - Right Detail Pane (Reuses WordStudyPanel)

    @ViewBuilder
    private var detailPane: some View {
        if let entry = appModel.dictionarySelectedEntry {
            ScrollView {
                WordStudyPanel(
                    entry: entry,
                    relationGlosses: appModel.dictionarySelectedGlosses,
                    onSelectWord: { word in
                        appModel.dictionarySearchText = word
                    }
                )
                .padding(.horizontal, LFSpacing.xl)
                .padding(.vertical, LFSpacing.sm)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minWidth: 440, maxWidth: .infinity, maxHeight: .infinity)
        } else {
            LFEmptyState(
                systemImage: "text.book.closed",
                title: "选择一个词条",
                message: "查看完整释义、双语例句、词根词缀、近反义词与历史词源。"
            )
            .frame(minWidth: 440, maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
