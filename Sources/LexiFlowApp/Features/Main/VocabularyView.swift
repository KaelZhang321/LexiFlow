import SwiftUI
import AppKit
import LexiFlowCore

struct VocabularyView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum DetailTab: String, CaseIterable, Identifiable {
        case details, contexts, history, notes
        var id: String { rawValue }
        var title: String {
            switch self {
            case .details: return "详情"
            case .contexts: return "语境"
            case .history: return "复习记录"
            case .notes: return "备注"
            }
        }
    }

    @State private var activeTab: DetailTab = .details
    @State private var newContextText = ""
    @State private var noteText = ""
    @State private var noteSaveTask: Task<Void, Never>?
    @State private var tagInput = ""
    @State private var savedIndicator = false
    @State private var showAddSheet = false
    @State private var newWordText = ""
    @State private var hoveredVocabID: String?
    @State private var isBatchMode = false
    @State private var selectedBatchIDs = Set<String>()
    @State private var showBatchTagSheet = false
    @State private var batchTagInput = ""
    @State private var showBatchDeleteConfirm = false
    @Namespace private var tabNamespace

    var body: some View {
        HSplitView {
            listPane
            inspectorPane
        }
        .background(LFColor.bgWindow)
        .task(id: appModel.vocabSearch) {
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            await appModel.refreshVocab()
        }
        .onChange(of: appModel.vocabFilter) { _, _ in
            Task { await appModel.refreshVocab() }
        }
        .onChange(of: appModel.vocabSort) { _, _ in
            appModel.applyVocabSort()
        }
        .onChange(of: appModel.selectedVocabID) { _, _ in
            noteText = appModel.selectedVocab?.customNote ?? ""
            tagInput = ""
            newContextText = ""
            savedIndicator = false
        }
        .onChange(of: appModel.selectedVocab?.customNote) { _, newValue in
            if let newValue, newValue != noteText { noteText = newValue }
        }
        .alert("删除 \(selectedBatchIDs.count) 个词条？", isPresented: $showBatchDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                let ids = Array(selectedBatchIDs)
                selectedBatchIDs.removeAll()
                isBatchMode = false
                Task { await appModel.batchDeleteVocab(ids: ids) }
            }
        } message: {
            Text("删除后 5 秒内仍可通过底部提示撤销。")
        }
        .sheet(isPresented: $showAddSheet) {
            addWordSheet
        }
        .sheet(isPresented: $showBatchTagSheet) {
            batchTagSheet
        }
    }

    // MARK: - Left List Pane

    private var listPane: some View {
        ZStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: LFSpacing.md) {
                // Search + Add
                HStack(spacing: LFSpacing.sm) {
                    LFSearchField(text: $appModel.vocabSearch, placeholder: "搜索生词…")
                    LFIconButton(systemImage: "plus", tooltip: "手动添加单词", tint: LFColor.accent, size: 30, iconSize: 14) {
                        showAddSheet = true
                    }
                }

                // Active Tag Filter Banner (from Sidebar)
                if let tag = appModel.vocabSelectedTag {
                    HStack(spacing: 6) {
                        Image(systemName: "tag.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(LFColor.accent)
                        Text("标签筛选：\(tag)")
                            .font(LFFont.caption(scale: scale, weight: .semibold))
                            .foregroundStyle(LFColor.accentSoftText)
                        Spacer()
                        Button {
                            appModel.vocabSelectedTag = nil
                            Task { await appModel.refreshVocab() }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(LFColor.accent)
                        }
                        .buttonStyle(.plain)
                        .help("清除标签筛选")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(LFColor.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                }

                // Wrap-around Filter Pills with Counts
                LFFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(VocabFilter.allCases, id: \.self) { filter in
                        let active = appModel.vocabFilter == filter
                        let count = appModel.vocabFilterCounts[filter]
                        Button {
                            appModel.vocabFilter = filter
                        } label: {
                            HStack(spacing: 4) {
                                Text(filter.title)
                                if let count, count > 0 {
                                    Text("\(count)")
                                        .monospacedDigit()
                                        .opacity(active ? 0.85 : 0.7)
                                }
                            }
                            .font(LFFont.footnote(scale: scale, weight: .medium))
                            .foregroundStyle(active ? LFColor.textOnAccent : LFColor.textSecondary)
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(active ? LFColor.accentFill : LFColor.fill)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("筛选：\(filter.title)")
                    }
                }

                // Sort & Batch Controls
                HStack(spacing: LFSpacing.sm) {
                    Menu {
                        ForEach(VocabSortOrder.allCases) { order in
                            Button {
                                appModel.vocabSort = order
                            } label: {
                                if appModel.vocabSort == order {
                                    Label(order.title, systemImage: "checkmark")
                                } else {
                                    Text(order.title)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("排序：\(appModel.vocabSort.title)")
                                .font(LFFont.footnote(scale: scale))
                                .foregroundStyle(LFColor.textSecondary)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(LFColor.textTertiary)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()

                    Spacer()

                    Button {
                        withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                            isBatchMode.toggle()
                            if !isBatchMode { selectedBatchIDs.removeAll() }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isBatchMode ? "checkmark.square.fill" : "checkmark.square")
                                .font(.system(size: 11))
                            Text(isBatchMode ? "完成" : "批量")
                                .font(LFFont.footnote(scale: scale, weight: .medium))
                        }
                        .foregroundStyle(isBatchMode ? LFColor.accent : LFColor.textSecondary)
                    }
                    .buttonStyle(.plain)
                }

                Divider().overlay(LFColor.borderSubtle)

                if appModel.vocab.isEmpty {
                    LFEmptyState(
                        systemImage: "star",
                        title: appModel.vocabSearch.isEmpty ? "还没有生词" : "没有匹配的词",
                        message: appModel.vocabSearch.isEmpty ? "按 ⌥D 划词或在翻译中心点击收藏，开始积累生词。" : "换个关键词或筛选条件试试。"
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(appModel.vocab) { item in
                                vocabRow(item)
                            }
                        }
                        .padding(.bottom, isBatchMode && !selectedBatchIDs.isEmpty ? 64 : LFSpacing.sm)
                    }
                    .onKeyPress(.downArrow) { moveSelection(delta: 1); return .handled }
                    .onKeyPress(.upArrow) { moveSelection(delta: -1); return .handled }
                }
            }
            .padding(LFSpacing.lg)

            // Batch Floating Action Bar
            if isBatchMode && !selectedBatchIDs.isEmpty {
                batchFloatingBar
                    .padding(.horizontal, LFSpacing.md)
                    .padding(.bottom, LFSpacing.md)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .frame(minWidth: 280, idealWidth: 330, maxWidth: 400, maxHeight: .infinity, alignment: .top)
        .background(LFColor.surface)
    }

    private func vocabRow(_ item: VocabItem) -> some View {
        let isSelected = appModel.selectedVocabID == item.id
        let isHovered = hoveredVocabID == item.id
        let isChecked = selectedBatchIDs.contains(item.id)
        let meta = appModel.vocabCardMeta[item.id]
        let dueInfo = dueStatus(meta: meta, archived: item.isArchived)

        return Button {
            if isBatchMode {
                if isChecked { selectedBatchIDs.remove(item.id) }
                else { selectedBatchIDs.insert(item.id) }
            } else {
                appModel.selectVocab(item.id)
            }
        } label: {
            HStack(spacing: LFSpacing.sm) {
                if isBatchMode {
                    Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .foregroundStyle(isChecked ? LFColor.accent : LFColor.textTertiary)
                        .transition(.opacity)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.word)
                        .font(LFFont.title3(scale: scale))
                        .foregroundStyle(isSelected ? LFColor.accentSoftText : LFColor.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if let phonetic = item.phonetic, !phonetic.isEmpty {
                            Text("/\(phonetic)/")
                                .font(LFFont.footnote(scale: scale))
                                .foregroundStyle(LFColor.textSecondary)
                                .lineLimit(1)
                        }
                        if !item.tags.isEmpty {
                            Text(item.tags.prefix(2).joined(separator: " · "))
                                .font(LFFont.caption(scale: scale, weight: .regular))
                                .foregroundStyle(LFColor.textTertiary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 4)

                if isHovered && !isBatchMode {
                    LFIconButton(systemImage: "speaker.wave.2", tooltip: "朗读 \(item.word)", tint: LFColor.accent, size: 28, iconSize: 12) {
                        appModel.speech.speak(text: item.word, language: "en", accent: "us")
                    }
                } else {
                    HStack(spacing: 5) {
                        if let meta {
                            Circle()
                                .fill(LFColor.cardStateColor(state: meta.state, stability: meta.stability, isArchived: item.isArchived))
                                .frame(width: 6, height: 6)
                        }
                        if let dueText = dueInfo.text {
                            Text(dueText)
                                .font(LFFont.caption(scale: scale, weight: .medium))
                                .foregroundStyle(dueInfo.color)
                        }
                    }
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
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering { hoveredVocabID = item.id }
            else if hoveredVocabID == item.id { hoveredVocabID = nil }
        }
        .contextMenu {
            Button { appModel.speech.speak(text: item.word, language: "en", accent: "us") } label: {
                Label("朗读", systemImage: "speaker.wave.2")
            }
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.word, forType: .string)
                appModel.showToast("已复制「\(item.word)」")
            } label: {
                Label("复制单词", systemImage: "doc.on.doc")
            }
            Button {
                Task { await appModel.beginSingleWordReview(vocabID: item.id) }
            } label: {
                Label("立即复习", systemImage: "graduationcap")
            }
            Divider()
            Button {
                Task { await appModel.archiveVocabWithUndo(id: item.id, archived: !item.isArchived) }
            } label: {
                Label(item.isArchived ? "取消归档" : "归档", systemImage: "archivebox")
            }
            Button(role: .destructive) {
                Task { await appModel.deleteVocabWithUndo(id: item.id) }
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var batchFloatingBar: some View {
        HStack(spacing: LFSpacing.sm) {
            Text("已选 \(selectedBatchIDs.count) 项")
                .font(LFFont.footnote(scale: scale, weight: .semibold))
                .foregroundStyle(LFColor.textPrimary)
            Spacer()
            Button("加标签") {
                showBatchTagSheet = true
            }
            .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))

            Button("归档") {
                let ids = Array(selectedBatchIDs)
                selectedBatchIDs.removeAll()
                isBatchMode = false
                Task { await appModel.batchArchiveVocab(ids: ids, archived: true) }
            }
            .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))

            Button("删除") {
                if selectedBatchIDs.count >= 10 {
                    showBatchDeleteConfirm = true
                } else {
                    let ids = Array(selectedBatchIDs)
                    selectedBatchIDs.removeAll()
                    isBatchMode = false
                    Task { await appModel.batchDeleteVocab(ids: ids) }
                }
            }
            .buttonStyle(LFButtonStyle(variant: .danger, size: .small))
        }
        .padding(.horizontal, LFSpacing.md)
        .frame(height: 44)
        .modifier(LFElevationModifier(level: .e3, cornerRadius: LFRadius.lg))
    }

    // MARK: - Right Inspector Pane

    @ViewBuilder
    private var inspectorPane: some View {
        if let item = appModel.selectedVocab {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    inspectorHeader(item)
                    detailTabBar
                }
                .padding(.horizontal, LFSpacing.xxxl)
                .padding(.top, LFSpacing.xxl)
                .padding(.bottom, LFSpacing.sm)
                .frame(maxWidth: LFSpacing.readingMaxWidth + 60, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)

                Divider().overlay(LFColor.borderSubtle)

                switch activeTab {
                case .details:
                    detailsTabContent(item)
                case .contexts:
                    ScrollView {
                        contextsTabContent(item)
                            .paddedInspectorColumn()
                    }
                case .history:
                    ScrollView {
                        reviewHistoryTabContent
                            .paddedInspectorColumn()
                    }
                case .notes:
                    ScrollView {
                        notesTabContent(item)
                            .paddedInspectorColumn()
                    }
                }
            }
        } else {
            LFEmptyState(
                systemImage: "sidebar.right",
                title: "选择左侧词条查看详情",
                message: "查看完整释义、例句、词根词缀、带中文释义的近反义词、搭配、词形、词源、语法、原句语境、复习记录与备注标签。"
            )
        }
    }

    private func inspectorHeader(_ item: VocabItem) -> some View {
        let meta = appModel.vocabCardMeta[item.id]
        return VStack(alignment: .leading, spacing: LFSpacing.md) {
            HStack(alignment: .top, spacing: LFSpacing.md) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                        Text(item.word)
                            .font(LFFont.wordMedium(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                            .textSelection(.enabled)
                        if let phonetic = item.phonetic ?? appModel.selectedEntry?.phoneticUS, !phonetic.isEmpty {
                            Text("/\(phonetic)/")
                                .font(LFFont.phonetic(scale: scale))
                                .foregroundStyle(LFColor.textSecondary)
                        }
                        LFIconButton(systemImage: "speaker.wave.2.fill", tooltip: "朗读 \(item.word)", tint: LFColor.accent, size: 28, iconSize: 13) {
                            let lang = appModel.selectedEntry?.language == "zh" ? "zh-CN" : "en"
                            appModel.speech.speak(text: item.word, language: lang, accent: "us")
                        }
                        if appModel.selectedEntry?.language != "zh" {
                            LFIconButton(systemImage: "speaker.wave.2", tooltip: "朗读 \(item.word)（英音）", tint: LFColor.textSecondary, size: 28, iconSize: 12) {
                                appModel.speech.speak(text: item.word, language: "en", accent: "uk")
                            }
                        }
                    }

                    // Status + Strength Meter + Metadata
                    HStack(spacing: LFSpacing.md) {
                        if let meta {
                            LFBadge(style: .state(meta.state, stability: meta.stability, archived: item.isArchived))
                            LFMemoryStrengthMeter(level: meta.strengthLevel)
                        } else if item.isArchived {
                            LFBadge(style: .state(.new, stability: 0, archived: true))
                        }
                        Text("查过 \(item.lookupCount) 次 · \(item.createdAt.formatted(date: .abbreviated, time: .omitted)) 加入")
                            .font(LFFont.caption(scale: scale, weight: .regular))
                            .foregroundStyle(LFColor.textTertiary)
                    }
                }

                Spacer(minLength: LFSpacing.sm)

                // AI Menu + More Actions
                Menu {
                    Button {
                        openAI(for: item, task: .wordExplanation)
                    } label: {
                        Label("AI 深度讲解", systemImage: "sparkles")
                    }
                    Button {
                        openAI(for: item, task: .sentenceMaking)
                    } label: {
                        Label("AI 语境造句", systemImage: "square.and.pencil")
                    }
                    Button {
                        openAI(for: item, task: .synonymDiscrimination)
                    } label: {
                        Label("AI 近义词辨析", systemImage: "arrow.triangle.branch")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(LFColor.ai)
                        Text("AI")
                            .font(LFFont.callout(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.textPrimary)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(LFColor.textTertiary)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(LFColor.surface)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                            .stroke(LFColor.borderDefault, lineWidth: 1)
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                Menu {
                    Button {
                        Task { await appModel.beginSingleWordReview(vocabID: item.id) }
                    } label: {
                        Label("立即复习此词", systemImage: "graduationcap")
                    }
                    Button {
                        appModel.lookupRelatedWord(item.word)
                    } label: {
                        Label("在翻译中心打开完整详解", systemImage: "arrow.up.forward.app")
                    }
                    Divider()
                    Button {
                        Task { await appModel.archiveSelected(!item.isArchived) }
                    } label: {
                        Label(item.isArchived ? "取消归档" : "归档词条", systemImage: "archivebox")
                    }
                    Button(role: .destructive) {
                        Task { await appModel.deleteSelectedVocab() }
                    } label: {
                        Label("删除词条（可撤销）", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(LFColor.textSecondary)
                        .frame(width: 30, height: 30)
                        .background(LFColor.surface)
                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                                .stroke(LFColor.borderDefault, lineWidth: 1)
                        )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("更多操作")
            }

            // 词典元信息：考纲、词频、来源（与翻译中心单词头保持一致）
            if let entry = appModel.selectedEntry {
                let examTags: [String] = {
                    var result: [String] = []
                    if entry.oxford3000 { result.append("Oxford 3000") }
                    result.append(contentsOf: entry.examTags.map { $0.uppercased() })
                    return result
                }()
                let freqTags: [String] = {
                    var result: [String] = []
                    if let collins = entry.collinsLevel, collins > 0 { result.append("Collins \(collins)★") }
                    if let bnc = entry.bncRank { result.append("BNC \(bnc)") }
                    if let frq = entry.frqRank { result.append("COCA \(frq)") }
                    return result
                }()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(examTags, id: \.self) { tag in
                            MetaChip(text: tag, tint: LFColor.info, softBackground: LFColor.infoSoft)
                        }
                        ForEach(freqTags, id: \.self) { tag in
                            MetaChip(text: tag, tint: LFColor.textSecondary)
                        }
                        SourceBadge(source: entry.source)
                    }
                }
            }

            if !item.tags.isEmpty {
                LFFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(item.tags, id: \.self) { tag in
                        MetaChip(text: tag, tint: LFColor.accentSoftText, softBackground: LFColor.accentSoft)
                    }
                }
            }
        }
    }

    private var detailTabBar: some View {
        HStack(spacing: LFSpacing.lg) {
            ForEach(DetailTab.allCases) { tab in
                let active = activeTab == tab
                let count: Int? = {
                    switch tab {
                    case .contexts: return appModel.selectedContexts.count
                    case .history: return appModel.selectedReviewLogs.count
                    default: return nil
                    }
                }()
                Button {
                    withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                        activeTab = tab
                    }
                } label: {
                    VStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Text(tab.title)
                                .font(LFFont.callout(scale: scale, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? LFColor.accent : LFColor.textSecondary)
                            if let count, count > 0 {
                                Text("\(count)")
                                    .font(LFFont.caption(scale: scale, weight: .regular).monospacedDigit())
                                    .foregroundStyle(active ? LFColor.accent : LFColor.textTertiary)
                            }
                        }
                        if active {
                            RoundedRectangle(cornerRadius: 1, style: .continuous)
                                .fill(LFColor.accent)
                                .frame(height: 2)
                                .matchedGeometryEffect(id: "vocabTab", in: tabNamespace)
                        } else {
                            Color.clear.frame(height: 2)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(LFColor.borderSubtle).frame(height: 1)
        }
    }

    // MARK: - Tab 1: Details（复用翻译中心完整的 WordStudyPanel，含全部可显示块）

    @ViewBuilder
    private func detailsTabContent(_ item: VocabItem) -> some View {
        if let entry = appModel.selectedEntry {
            WordStudyPanel(
                entry: entry,
                relationGlosses: appModel.selectedRelationGlosses,
                userExamples: appModel.selectedUserExamples,
                onSelectWord: { word in appModel.lookupRelatedWord(word) },
                contentPaddingHorizontal: LFSpacing.xxxl,
                showsHeaderCard: false
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let system = appModel.selectedSystemDefinition, !system.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    LFSectionHeader(title: "系统词典释义")
                    DefinitionListView(groups: DictionaryDefinitionFormatter.parseSystemDefinition(system))
                }
                .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
                .paddedInspectorColumn()
            }
        } else {
            ScrollView {
                LFEmptyState(
                    systemImage: "book.closed",
                    title: "暂无词典释义",
                    message: "该词条尚未在本地词库中找到完整释义，可切换至「备注」或「语境」补充学习内容。"
                )
                .padding(LFSpacing.xxl)
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Tab 2: Contexts

    private func contextsTabContent(_ item: VocabItem) -> some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            if appModel.selectedContexts.isEmpty {
                Text("暂无语境。在下方补充一条原句，或划词前选中整句即可自动带入。")
                    .font(LFFont.callout(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
            } else {
                ForEach(appModel.selectedContexts) { context in
                    HStack(alignment: .top, spacing: LFSpacing.md) {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(LFColor.accent)
                            .frame(width: 3)
                        VStack(alignment: .leading, spacing: 6) {
                            LFInteractiveWordWrap(sentence: context.sentence, highlightWord: item.word, serif: true, fontSize: 15)
                                .environmentObject(appModel)
                            if let translation = context.sentenceTranslation, !translation.isEmpty {
                                Text(translation)
                                    .font(LFFont.body(scale: scale))
                                    .foregroundStyle(LFColor.textSecondary)
                                    .lfBodyLineSpacing()
                            }
                            HStack(spacing: LFSpacing.sm) {
                                if let app = context.sourceApp, !app.isEmpty {
                                    MetaChip(text: app)
                                }
                                Text(context.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(LFFont.caption(scale: scale, weight: .regular))
                                    .foregroundStyle(LFColor.textTertiary)
                                Spacer()
                                LFIconButton(systemImage: "speaker.wave.2", tooltip: "朗读原句", iconSize: 12) {
                                    appModel.speech.speak(text: context.sentence, language: "en", accent: "us")
                                }
                                LFIconButton(systemImage: "doc.on.doc", tooltip: "复制原句", iconSize: 12) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(context.sentence, forType: .string)
                                    appModel.showToast("已复制语境原句")
                                }
                                LFIconButton(systemImage: "trash", tooltip: "删除这条语境", tint: LFColor.textTertiary, iconSize: 12) {
                                    Task { await appModel.deleteContext(context.id) }
                                }
                            }
                        }
                    }
                    .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e0)
                }
            }

            HStack(spacing: LFSpacing.sm) {
                TextField("补充一条语境原句…", text: $newContextText)
                    .textFieldStyle(.plain)
                    .font(LFFont.callout(scale: scale))
                    .padding(.horizontal, LFSpacing.md)
                    .frame(height: 34)
                    .background(LFColor.surface)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                            .stroke(LFColor.borderDefault, lineWidth: 1)
                    )
                    .onSubmit { addContext() }
                Button("添加语境") { addContext() }
                    .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                    .disabled(newContextText.trimmed.isEmpty)
            }
        }
    }

    // MARK: - Tab 3: Review History Timeline

    private var reviewHistoryTabContent: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            if appModel.selectedReviewLogs.isEmpty {
                LFEmptyState(
                    systemImage: "clock.arrow.circlepath",
                    title: "暂无复习记录",
                    message: "在学习中心完成该词的复习后，每次评分与记忆间隔变化会记录在这里。"
                )
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(appModel.selectedReviewLogs) { log in
                        HStack(spacing: LFSpacing.md) {
                            Circle()
                                .fill(LFColor.ratingColor(log.rating))
                                .frame(width: 8, height: 8)
                            Text(log.rating.label)
                                .font(LFFont.callout(scale: scale, weight: .semibold))
                                .foregroundStyle(LFColor.ratingColor(log.rating))
                                .frame(width: 44, alignment: .leading)
                            MetaChip(text: log.mode.title)
                            Spacer()
                            Text("间隔 → \(FSRSScheduler.formatIntervalDays(log.scheduledDaysAfter))")
                                .font(LFFont.footnote(scale: scale, weight: .medium).monospacedDigit())
                                .foregroundStyle(LFColor.textSecondary)
                            Text(log.reviewedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(LFFont.caption(scale: scale, weight: .regular))
                                .foregroundStyle(LFColor.textTertiary)
                        }
                        .padding(.vertical, LFSpacing.md)
                        if log.id != appModel.selectedReviewLogs.last?.id {
                            Divider().overlay(LFColor.borderSubtle)
                        }
                    }
                }
                .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
            }
        }
    }

    // MARK: - Tab 4: Notes & Token Tags

    private func notesTabContent(_ item: VocabItem) -> some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            VStack(alignment: .leading, spacing: LFSpacing.sm) {
                HStack {
                    LFOverline(title: "个人备注")
                    Spacer()
                    if savedIndicator {
                        Text("已保存 ✓")
                            .font(LFFont.caption(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.success)
                            .transition(.opacity)
                    }
                }
                TextEditor(text: $noteText)
                    .font(LFFont.body(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(LFSpacing.sm)
                    .frame(minHeight: 110)
                    .background(LFColor.fill)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                    .onChange(of: noteText) { _, newVal in
                        guard newVal != item.customNote else { return }
                        noteSaveTask?.cancel()
                        noteSaveTask = Task {
                            try? await Task.sleep(for: .milliseconds(600))
                            guard !Task.isCancelled else { return }
                            if noteText == newVal && appModel.selectedVocabID == item.id {
                                await appModel.updateNoteForSelected(newVal)
                                flashSaved()
                            }
                        }
                    }
            }
            .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)

            VStack(alignment: .leading, spacing: LFSpacing.md) {
                LFOverline(title: "标签管理")

                if !item.tags.isEmpty {
                    LFFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                        ForEach(item.tags, id: \.self) { tag in
                            HStack(spacing: 4) {
                                Text(tag)
                                    .font(LFFont.footnote(scale: scale, weight: .medium))
                                    .foregroundStyle(LFColor.accentSoftText)
                                Button {
                                    var next = item.tags
                                    next.removeAll { $0 == tag }
                                    Task {
                                        await appModel.updateTagsForSelected(next)
                                        flashSaved()
                                    }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(LFColor.accentSoftText)
                                }
                                .buttonStyle(.plain)
                                .help("移除标签「\(tag)」")
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(LFColor.accentSoft)
                            .clipShape(Capsule())
                        }
                    }
                }

                HStack(spacing: LFSpacing.sm) {
                    TextField("输入新标签并回车添加…", text: $tagInput)
                        .textFieldStyle(.plain)
                        .font(LFFont.callout(scale: scale))
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(LFColor.fill)
                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                        .onSubmit { appendTag(to: item) }
                    Button("添加") { appendTag(to: item) }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                        .disabled(tagInput.trimmed.isEmpty)
                }

                // Autocomplete from existing tags
                let suggestions = appModel.allTags.map(\.tag).filter { existing in
                    !item.tags.contains(where: { $0.caseInsensitiveCompare(existing) == .orderedSame }) &&
                    (tagInput.trimmed.isEmpty || existing.localizedCaseInsensitiveContains(tagInput.trimmed))
                }.prefix(8)
                if !suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("常用标签")
                            .font(LFFont.caption(scale: scale, weight: .regular))
                            .foregroundStyle(LFColor.textTertiary)
                        LFFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                            ForEach(Array(suggestions), id: \.self) { tag in
                                Button {
                                    var next = item.tags
                                    next.append(tag)
                                    Task {
                                        await appModel.updateTagsForSelected(next)
                                        flashSaved()
                                    }
                                } label: {
                                    Text("+ \(tag)")
                                        .font(LFFont.caption(scale: scale, weight: .medium))
                                        .foregroundStyle(LFColor.textSecondary)
                                        .padding(.horizontal, 8)
                                        .frame(height: 22)
                                        .background(LFColor.fill)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
        }
    }

    // MARK: - Sheets & Helpers

    private var addWordSheet: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            Text("手动添加单词")
                .font(LFFont.title2(scale: scale))
                .foregroundStyle(LFColor.textPrimary)
            Text("将自动补全本地词典释义、音标与例句，并按原形归并。")
                .font(LFFont.footnote(scale: scale))
                .foregroundStyle(LFColor.textSecondary)
            TextField("输入单词或短语", text: $newWordText)
                .textFieldStyle(.roundedBorder)
                .onSubmit { submitManualWord() }
            HStack {
                Spacer()
                Button("取消") { showAddSheet = false }
                    .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                Button("添加") { submitManualWord() }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
                    .disabled(newWordText.trimmed.isEmpty)
            }
        }
        .padding(LFSpacing.xl)
        .frame(width: 360)
    }

    private var batchTagSheet: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            Text("批量添加标签（\(selectedBatchIDs.count) 项）")
                .font(LFFont.title2(scale: scale))
                .foregroundStyle(LFColor.textPrimary)
            TextField("输入标签名称（如 考研 / 高频）", text: $batchTagInput)
                .textFieldStyle(.roundedBorder)
                .onSubmit { commitBatchTag() }
            HStack {
                Spacer()
                Button("取消") { showBatchTagSheet = false }
                    .buttonStyle(LFButtonStyle(variant: .secondary, size: .regular))
                Button("应用标签") { commitBatchTag() }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
                    .disabled(batchTagInput.trimmed.isEmpty)
            }
        }
        .padding(LFSpacing.xl)
        .frame(width: 360)
    }

    private func submitManualWord() {
        let text = newWordText
        newWordText = ""
        showAddSheet = false
        Task { await appModel.addManualWord(text) }
    }

    private func commitBatchTag() {
        let tag = batchTagInput.trimmed
        guard !tag.isEmpty else { return }
        let ids = Array(selectedBatchIDs)
        batchTagInput = ""
        showBatchTagSheet = false
        selectedBatchIDs.removeAll()
        isBatchMode = false
        Task { await appModel.batchAddTag(ids: ids, tag: tag) }
    }

    private func addContext() {
        let text = newContextText
        guard !text.trimmed.isEmpty else { return }
        newContextText = ""
        Task { await appModel.addContextToSelected(text) }
    }

    private func appendTag(to item: VocabItem) {
        let cleaned = tagInput.trimmed
        guard !cleaned.isEmpty else { return }
        tagInput = ""
        var next = item.tags
        if !next.contains(where: { $0.caseInsensitiveCompare(cleaned) == .orderedSame }) {
            next.append(cleaned)
            Task {
                await appModel.updateTagsForSelected(next)
                flashSaved()
            }
        }
    }

    private func flashSaved() {
        withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
            savedIndicator = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation { savedIndicator = false }
        }
    }

    private func moveSelection(delta: Int) {
        guard !appModel.vocab.isEmpty else { return }
        guard let currentID = appModel.selectedVocabID,
              let idx = appModel.vocab.firstIndex(where: { $0.id == currentID }) else {
            appModel.selectVocab(appModel.vocab.first?.id)
            return
        }
        let next = min(max(idx + delta, 0), appModel.vocab.count - 1)
        appModel.selectVocab(appModel.vocab[next].id)
    }

    private func openAI(for item: VocabItem, task: AITaskType) {
        var parts: [String] = []
        if let zh = appModel.selectedEntry?.definitionZH, !zh.isEmpty { parts.append("词典释义：\(zh)") }
        for context in appModel.selectedContexts.prefix(3) {
            parts.append("语境：\(context.sentence)" + (context.sentenceTranslation.map { "（\($0)）" } ?? ""))
        }
        appModel.presentAIAssistant(task: task, input: item.word, context: parts.joined(separator: "\n"))
    }

    private func dueStatus(meta: VocabCardMeta?, archived: Bool) -> (text: String?, color: Color) {
        if archived { return ("已归档", LFColor.textTertiary) }
        guard let meta else { return ("新词", LFColor.info) }
        if meta.state == .new { return ("新词", LFColor.info) }
        guard let dueAt = meta.dueAt else { return (nil, LFColor.textTertiary) }
        let now = Date()
        let cal = Calendar.current
        if dueAt < cal.startOfDay(for: now) { return ("已逾期", LFColor.danger) }
        if cal.isDateInToday(dueAt) || dueAt <= now { return ("今天", LFColor.warning) }
        if cal.isDateInTomorrow(dueAt) { return ("明天", LFColor.textTertiary) }
        let days = max(1, cal.dateComponents([.day], from: now, to: dueAt).day ?? 1)
        return ("\(days) 天", LFColor.textTertiary)
    }
}

private extension View {
    /// 生词本右侧检查器列统一内边距与最大阅读宽度。
    func paddedInspectorColumn() -> some View {
        self
            .padding(.horizontal, LFSpacing.xxxl)
            .padding(.vertical, LFSpacing.lg)
            .frame(maxWidth: LFSpacing.readingMaxWidth + 60, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
