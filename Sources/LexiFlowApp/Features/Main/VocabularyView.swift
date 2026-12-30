import SwiftUI
import LexiFlowCore

struct VocabularyView: View {
    @EnvironmentObject var appModel: AppModel
    @State private var newContextText = ""
    @State private var noteText = ""
    @State private var tagsText = ""
    @State private var showDeleteConfirm = false
    @State private var showAddSheet = false
    @State private var newWordText = ""
    @State private var hoveredVocabID: String?

    var body: some View {
        HSplitView {
            listPane
            inspectorPane
        }
        .task(id: appModel.vocabSearch) {
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            await appModel.refreshVocab()
        }
        .onChange(of: appModel.vocabFilter) { _, _ in
            Task { await appModel.refreshVocab() }
        }
        .onChange(of: appModel.selectedVocabID) { _, _ in
            noteText = appModel.selectedVocab?.customNote ?? ""
            tagsText = appModel.selectedVocab?.tags.joined(separator: ", ") ?? ""
            newContextText = ""
        }
        .onChange(of: appModel.selectedVocab?.customNote) { _, newValue in
            if let newValue, newValue != noteText { noteText = newValue }
        }
        .alert("删除词条？", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                Task { await appModel.deleteSelectedVocab() }
            }
        } message: {
            Text("将同时删除该词的全部语境与复习记录，且不可恢复。")
        }
        .sheet(isPresented: $showAddSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text("手动添加单词")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("将自动补全本地词典释义、音标与例句；按原形归并。")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                TextField("输入单词或短语", text: $newWordText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { submitManualWord() }
                    .accessibilityLabel("要添加的单词")
                HStack {
                    Spacer()
                    Button("取消") {
                        showAddSheet = false
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    Button("添加") {
                        submitManualWord()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(newWordText.trimmed.isEmpty)
                }
            }
            .padding(20)
            .frame(width: 360)
        }
    }

    private func submitManualWord() {
        let text = newWordText
        newWordText = ""
        showAddSheet = false
        Task { await appModel.addManualWord(text) }
    }

    private var listPane: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Theme.textTertiary)
                TextField("搜索生词…", text: $appModel.vocabSearch)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .accessibilityLabel("搜索生词")
                if !appModel.vocabSearch.isEmpty {
                    Button {
                        appModel.vocabSearch = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除搜索")
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(Theme.fill)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(VocabFilter.allCases, id: \.self) { filter in
                        Button {
                            appModel.vocabFilter = filter
                        } label: {
                            Text(filter.title)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(appModel.vocabFilter == filter ? Theme.accent : Theme.textSecondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(appModel.vocabFilter == filter ? Theme.accentSoft : Theme.fill)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("筛选：\(filter.title)")
                    }
                }
            }

            HStack {
                Button {
                    showAddSheet = true
                } label: {
                    Label("手动添加单词", systemImage: "plus")
                }
                .buttonStyle(GhostButtonStyle())
                Spacer()
                Text("共 \(appModel.vocab.count) 个")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }

            if appModel.vocab.isEmpty {
                EmptyStateView(
                    systemImage: "book",
                    title: appModel.vocabSearch.isEmpty ? "还没有生词" : "没有匹配的词",
                    message: appModel.vocabSearch.isEmpty ? "选中文字按 ⌥D 划词，在浮窗中点击“收藏”。" : "换个关键词或筛选条件试试。"
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(appModel.vocab) { item in
                            let isSelected = appModel.selectedVocabID == item.id
                            Button {
                                appModel.selectVocab(item.id)
                            } label: {
                                vocabRow(item, isSelected: isSelected, isHovered: hoveredVocabID == item.id)
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                if hovering { hoveredVocabID = item.id }
                                else if hoveredVocabID == item.id { hoveredVocabID = nil }
                            }
                            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(14)
        .frame(minWidth: 280, idealWidth: 330, maxWidth: 400, maxHeight: .infinity, alignment: .top)
        .background(Theme.content)
    }

    private func vocabRow(_ item: VocabItem, isSelected: Bool, isHovered: Bool) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.word)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isSelected ? Theme.accent : Theme.textPrimary)
                    if item.isArchived {
                        Text("已归档")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                HStack(spacing: 6) {
                    if let phonetic = item.phonetic, !phonetic.isEmpty {
                        Text(phonetic)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if !item.tags.isEmpty {
                        Text(item.tags.prefix(2).joined(separator: ","))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
            if item.lookupCount > 1 {
                Text("\(item.lookupCount)×")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Theme.accentSoft)
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Theme.accentSoft : (isHovered ? Theme.fill.opacity(0.75) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(isSelected ? Theme.accent.opacity(0.30) : Color.clear, lineWidth: 1)
        )
        .overlay(alignment: .leading) {
            if isSelected {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Theme.accent)
                    .frame(width: 3)
                    .padding(.vertical, 7)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .animation(.easeOut(duration: 0.14), value: isSelected)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var inspectorPane: some View {
        if let item = appModel.selectedVocab {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    inspectorHeader(item)
                    definitionsSection
                    knowledgeSections(item)
                    contextsSection(item)
                    notesSection(item)
                    actionsSection(item)
                }
                .padding(22)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            EmptyStateView(
                systemImage: "sidebar.right",
                title: "选择左侧词条查看详情",
                message: "每个词条包含释义、语境、备注、标签与复习信息。"
            )
        }
    }

    private func inspectorHeader(_ item: VocabItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(item.word)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
                if let phonetic = item.phonetic, !phonetic.isEmpty {
                    Text(phonetic)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                if item.isArchived {
                    MetaChip(text: "已归档", tint: Theme.textSecondary)
                }
            }
            HStack(spacing: 8) {
                MetaChip(text: "查询 \(item.lookupCount) 次", tint: Theme.accent)
                if item.priorityBoost > 0 {
                    MetaChip(text: String(format: "优先级 +%.2f", item.priorityBoost), tint: Theme.textSecondary)
                }
                MetaChip(text: "加入于 \(item.createdAt.formatted(date: .abbreviated, time: .omitted))", tint: Theme.textSecondary)
            }
            if !item.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(item.tags, id: \.self) { tag in
                            MetaChip(text: tag.uppercased(), tint: Theme.posColor("n."))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var definitionsSection: some View {
        if let entry = appModel.selectedEntry {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionTitle(title: "释义")
                    Spacer()
                    SourceBadge(source: entry.source)
                }
                let zhGroups = DictionaryDefinitionFormatter.parseChinese(entry.definitionZH)
                if !zhGroups.isEmpty {
                    DefinitionListView(groups: zhGroups)
                }
                if let en = entry.definitionEN, !en.isEmpty {
                    let enGroups = DictionaryDefinitionFormatter.parseEnglish(en)
                    if !enGroups.isEmpty {
                        Divider()
                        Text("英文释义")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                        DefinitionListView(groups: Array(enGroups.prefix(3)), compact: true)
                    }
                }
            }
            .cardBackground()
        } else if let system = appModel.selectedSystemDefinition, !system.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionTitle(title: "系统词典释义")
                    Spacer()
                    MetaChip(text: "系统词典")
                }
                let groups = DictionaryDefinitionFormatter.parseSystemDefinition(system)
                DefinitionListView(groups: groups)
            }
            .cardBackground()
        }
    }

    @ViewBuilder
    private func knowledgeSections(_ item: VocabItem) -> some View {
        let roots: [RootAffix] = {
            if let entry = appModel.selectedEntry {
                return WordRootsView.merged(dictionaryRoots: entry.dictionaryRoots, word: entry.word)
            }
            return WordRootAnalyzer.analyze(word: item.lemma.isEmpty ? item.word : item.lemma)
        }()
        let relations = appModel.selectedEntry?.relations ?? []

        if !roots.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "词根词缀")
                WordRootsView(roots: roots)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBackground()
        }

        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "近义词与反义词")
            WordRelationsView(relations: relations, glosses: appModel.selectedRelationGlosses)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private func contextsSection(_ item: VocabItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(
                title: "语境 \(appModel.selectedContexts.count)",
                subtitle: "收藏时捕获的原句，按新增时间倒序排列，互不覆盖"
            )
            if appModel.selectedContexts.isEmpty {
                Text("暂无语境。可以在下方补充一条原句，或在划词前选中整句。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(appModel.selectedContexts) { context in
                        HStack(alignment: .top, spacing: 8) {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(Theme.accent)
                                .frame(width: 3)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(context.sentence)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                                if let translation = context.sentenceTranslation, !translation.isEmpty {
                                    Text(translation)
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                HStack(spacing: 6) {
                                    if let app = context.sourceApp, !app.isEmpty {
                                        Text(app)
                                    }
                                    Text(context.createdAt.formatted(date: .abbreviated, time: .shortened))
                                }
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.textTertiary)
                            }
                            Spacer(minLength: 4)
                            Button {
                                Task { await appModel.deleteContext(context.id) }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("删除这条语境")
                        }
                        .padding(9)
                        .background(Theme.fill.opacity(0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
            HStack(spacing: 8) {
                TextField("补充一条语境原句…", text: $newContextText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(Theme.fill)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onSubmit { addContext() }
                    .accessibilityLabel("新语境原句")
                Button("添加语境") { addContext() }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(newContextText.trimmed.isEmpty)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private func addContext() {
        let text = newContextText
        guard !text.trimmed.isEmpty else { return }
        newContextText = ""
        Task { await appModel.addContextToSelected(text) }
    }

    private func notesSection(_ item: VocabItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "备注与标签")
            TextField("自定义备注…", text: $noteText, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .lineLimit(2...5)
                .padding(9)
                .background(Theme.fill)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityLabel("词条备注")
            HStack(spacing: 8) {
                TextField("标签，用逗号分隔", text: $tagsText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(Theme.fill)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityLabel("词条标签")
                Button("保存") {
                    let tags = tagsText
                        .split(whereSeparator: { ",， ".contains($0) })
                        .map { String($0).trimmed }
                        .filter { !$0.isEmpty }
                    let note = noteText
                    Task {
                        await appModel.updateNoteForSelected(note)
                        await appModel.updateTagsForSelected(tags)
                        appModel.showToast("已保存")
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(
                    noteText == item.customNote &&
                    tagsText == item.tags.joined(separator: ", ")
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private func actionsSection(_ item: VocabItem) -> some View {
        HStack(spacing: 10) {
            Button {
                var parts: [String] = []
                if let zh = appModel.selectedEntry?.definitionZH, !zh.isEmpty { parts.append("词典释义：\(zh)") }
                if let en = appModel.selectedEntry?.definitionEN, !en.isEmpty { parts.append("英文释义：\(String(en.prefix(400)))") }
                for context in appModel.selectedContexts.prefix(3) {
                    parts.append("语境：\(context.sentence)" + (context.sentenceTranslation.map { "（\($0)）" } ?? ""))
                }
                appModel.presentAIAssistant(task: .wordExplanation, input: item.word, context: parts.joined(separator: "\n"))
            } label: {
                Label("AI 讲解", systemImage: "sparkles")
            }
            .buttonStyle(SecondaryButtonStyle())

            Button {
                var parts: [String] = []
                for context in appModel.selectedContexts.prefix(3) {
                    parts.append("语境：\(context.sentence)" + (context.sentenceTranslation.map { "（\($0)）" } ?? ""))
                }
                appModel.presentAIAssistant(task: .sentenceMaking, input: item.word, context: parts.joined(separator: "\n"))
            } label: {
                Label("AI 造句", systemImage: "square.and.pencil")
            }
            .buttonStyle(SecondaryButtonStyle())

            Button(item.isArchived ? "取消归档" : "归档") {
                Task { await appModel.archiveSelected(!item.isArchived) }
            }
            .buttonStyle(SecondaryButtonStyle())

            Button("删除词条", role: .destructive) {
                showDeleteConfirm = true
            }
            .buttonStyle(SecondaryButtonStyle())
            .foregroundStyle(Theme.danger)

            Spacer()
        }
    }
}
