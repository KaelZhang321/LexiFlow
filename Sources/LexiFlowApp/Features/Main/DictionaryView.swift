import SwiftUI
import LexiFlowCore

struct DictionaryView: View {
    @EnvironmentObject var appModel: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                SectionTitle(title: "词典中心", subtitle: "离线查询 · ECDICT mini · 系统词典兜底 · 前缀与释义检索")
                Spacer()
                if appModel.dictionarySearchMilliseconds > 0 {
                    Text("\(appModel.dictionarySearchMilliseconds) ms")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Theme.textTertiary)
                TextField("输入单词或前缀…", text: $appModel.dictionarySearchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .accessibilityLabel("词典搜索")
                if !appModel.dictionarySearchText.isEmpty {
                    Button {
                        appModel.dictionarySearchText = ""
                        Task { await appModel.searchDictionary("") }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除词典搜索")
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(Theme.content)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))

            HSplitView {
                resultsPane
                detailPane
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            sourceFooter
        }
        .padding(24)
        .task(id: appModel.dictionarySearchText) {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            await appModel.searchDictionary(appModel.dictionarySearchText)
        }
    }

    private var resultsPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            if appModel.dictionarySearchText.trimmed.isEmpty {
                EmptyStateView(
                    systemImage: "text.book.closed",
                    title: "搜索离线词典",
                    message: "支持精确单词、词形归并与释义关键词（如 architecture 或 建筑）。"
                )
            } else if appModel.dictionaryResults.isEmpty {
                EmptyStateView(
                    systemImage: "magnifyingglass",
                    title: "本地词典未找到",
                    message: "可尝试输入词根或前缀；划词时若本地未收录会回退到系统词典与翻译。"
                )
            } else {
                List(selection: Binding(
                    get: { appModel.dictionarySelectedEntry?.id },
                    set: { id in
                        if let id { appModel.dictionarySelectedEntry = appModel.dictionaryResults.first(where: { $0.id == id }) }
                    }
                )) {
                    ForEach(appModel.dictionaryResults) { entry in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(entry.word)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                if let phonetic = entry.phoneticUS, !phonetic.isEmpty {
                                    Text(phonetic)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                            }
                            Text(DictionaryDefinitionFormatter.preview(DictionaryDefinitionFormatter.parseChinese(entry.definitionZH), limit: 70))
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                        }
                        .padding(.vertical, 3)
                        .tag(entry.id)
                        .accessibilityElement(children: .combine)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(minWidth: 260, idealWidth: 310, maxWidth: 400, maxHeight: .infinity, alignment: .top)
        .background(Theme.content)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private var detailPane: some View {
        if let entry = appModel.dictionarySelectedEntry {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    WordHeaderView(entry: entry, sources: appModel.sources)
                    Divider()
                    let zh = DictionaryDefinitionFormatter.parseChinese(entry.definitionZH)
                    if !zh.isEmpty {
                        DefinitionListView(groups: zh)
                    }
                    if let en = entry.definitionEN, !en.isEmpty {
                        let enGroups = DictionaryDefinitionFormatter.parseEnglish(en)
                        if !enGroups.isEmpty {
                            Divider()
                            Text("英文释义")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                            DefinitionListView(groups: Array(enGroups.prefix(4)), compact: true)
                        }
                    }
                    if !entry.relations.isEmpty {
                        Divider()
                        Text("相关词")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(entry.relations, id: \.self) { relation in
                                    MetaChip(text: "\(relation.type.rawValue): \(relation.word)")
                                }
                            }
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            EmptyStateView(
                systemImage: "book",
                title: "选择一个词条",
                message: "查看音标、考纲标签、词频排名与完整释义。"
            )
        }
    }

    private var sourceFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "doc.text")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                Text("已装词库与许可")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
            }
            ForEach(appModel.sources) { source in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(source.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                    Text(source.version ?? "")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                    MetaChip(text: source.license)
                    Spacer()
                    Text(source.attribution)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
            }
            if appModel.sources.isEmpty {
                Text("词库加载中…")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.content.opacity(0.7))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
