import SwiftUI
import AppKit
import UniformTypeIdentifiers
import LexiFlowCore

struct TranslateView: View {
    @EnvironmentObject var appModel: AppModel
    @State private var dragStartHeight: CGFloat?
    @State private var liveSourceHeight: CGFloat?
    @State private var showDocumentImporter = false

    private var inputModeLabel: String {
        let text = appModel.translateInput.trimmed
        guard !text.isEmpty else { return "自动识别" }
        if PanelViewModel.isWordLike(text) { return "单词" }
        let sentenceEnds = text.filter { ".!?。！？".contains($0) }.count
        if text.count > 500 || sentenceEnds >= 3 { return "段落" }
        return "句子"
    }

    private var pairTitle: String {
        let base = appModel.translatePair == .enToZh ? "英语 → 简体中文" : "简体中文 → 英语"
        return appModel.prefs.autoTranslateDirection ? "自动 · \(base)" : base
    }

    private var documentTypes: [UTType] {
        var types: [UTType] = [.pdf, .plainText]
        if let markdown = UTType(filenameExtension: "md") { types.append(markdown) }
        if let docx = UTType(filenameExtension: "docx") { types.append(docx) }
        return types
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let cleaned = appModel.cleanedText, cleaned.wasCleaned {
                cleanBanner(cleaned)
            }
            if let error = appModel.translateError {
                ErrorBanner(message: error, actionTitle: "重试", action: {
                    appModel.translateCurrent()
                })
            }
            GeometryReader { proxy in
                let totalHeight = proxy.size.height
                let minSource: CGFloat = 96
                let minTarget: CGFloat = 220
                let handleHeight: CGFloat = 14
                let maxSource = max(minSource, totalHeight - minTarget - handleHeight)
                let persistedRatio = min(max(appModel.prefs.translateSourceRatio, 0.15), 0.55)
                let baseHeight = min(max(totalHeight * persistedRatio, minSource), maxSource)
                let topHeight = min(max(liveSourceHeight ?? baseHeight, minSource), maxSource)
                VStack(spacing: 0) {
                    sourcePane
                        .frame(height: topHeight)
                    splitHandle(totalHeight: totalHeight, currentHeight: topHeight)
                    targetPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .padding(20)
        .task { await appModel.refreshRecentLookups() }
        .editorialBackground()
        .fileImporter(isPresented: $showDocumentImporter, allowedContentTypes: documentTypes) { result in
            switch result {
            case .success(let url):
                Task { await appModel.importDocument(url) }
            case .failure(let error):
                appModel.showToast("选择文档失败：\(error.localizedDescription)")
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let previous = appModel.translateBackStack.last {
                Button {
                    appModel.goBackInTranslate()
                } label: {
                    Label("返回上一词", systemImage: "chevron.left")
                        .lineLimit(1)
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityLabel("返回上一个查询 \(previous.input)")
            }
            SectionTitle(title: "翻译", subtitle: "单词详解（词根词缀 · 例句 · 语法 · 英美读音 · 微课）与设备端翻译")
            Spacer()
            historyMenu
            HStack(spacing: 4) {
                autoPairButton()
                pairButton(title: "英 → 中", pair: .enToZh)
                pairButton(title: "中 → 英", pair: .zhToEn)
            }
            .padding(3)
            .background(Theme.fill)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            Button {
                appModel.swapTranslatePair()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .frame(width: 18)
            }
            .buttonStyle(SecondaryButtonStyle())
            .accessibilityLabel("交换语言并交换原文与译文")
        }
    }

    private func autoPairButton() -> some View {
        Button {
            appModel.updatePrefs { $0.autoTranslateDirection = true }
            let trimmed = appModel.translateInput.trimmed
            if !trimmed.isEmpty {
                appModel.translatePair = LanguagePair.detect(for: trimmed)
            }
        } label: {
            Text("自动")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(appModel.prefs.autoTranslateDirection ? Theme.accent : Theme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(appModel.prefs.autoTranslateDirection ? Theme.accentSoft : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("自动检测输入语言并切换翻译方向")
    }

    private func pairButton(title: String, pair: LanguagePair) -> some View {
        Button {
            appModel.updatePrefs { $0.autoTranslateDirection = false }
            appModel.translatePair = pair
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(appModel.translatePair == pair ? Theme.accent : Theme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(appModel.translatePair == pair ? Theme.accentSoft : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pair == .enToZh ? "英语翻译为简体中文" : "简体中文翻译为英语")
    }

    private var historyMenu: some View {
        Menu {
            if appModel.translationHistory.isEmpty {
                Text("暂无翻译历史")
            } else {
                ForEach(appModel.translationHistory.prefix(12)) { item in
                    Button {
                        appModel.applyHistoryItem(item)
                    } label: {
                        Text(historyLabel(item))
                    }
                }
                Divider()
                Button("清空翻译历史") {
                    Task { await appModel.clearTranslationHistory() }
                }
            }
        } label: {
            Label("历史", systemImage: "clock.arrow.circlepath")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("最近翻译历史")
    }

    private func historyLabel(_ item: TranslationHistoryItem) -> String {
        let preview = item.sourceText.split(whereSeparator: { $0.isNewline }).first.map(String.init) ?? item.sourceText
        let trimmed = preview.count > 36 ? String(preview.prefix(36)) + "…" : preview
        return "\(item.sourceLang) → \(item.targetLang) · \(trimmed)"
    }

    private func cleanBanner(_ cleaned: CleanedText) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "wand.and.stars")
                .foregroundStyle(Theme.accent)
            Text("已自动清洗文本：\(cleaned.summary)")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Button("撤销清洗") {
                appModel.undoTextCleaning()
            }
            .buttonStyle(GhostButtonStyle())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.accentSoft)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - Source

    private var sourcePane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("原文")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                MetaChip(text: inputModeLabel)
                if let doc = appModel.translateDocumentName {
                    MetaChip(text: "文档 · \(doc)", tint: Theme.accent)
                }
                Spacer()
                Button {
                    showDocumentImporter = true
                } label: {
                    Label("导入文档", systemImage: "doc.badge.plus")
                }
                .buttonStyle(GhostButtonStyle())
                .disabled(appModel.isImportingDocument)
                .accessibilityLabel("导入 PDF、TXT、Markdown 或 DOCX 文档")
                if appModel.isImportingDocument {
                    ProgressView().controlSize(.small)
                }
                Button("粘贴") {
                    appModel.pasteIntoSentenceInput()
                }
                .buttonStyle(GhostButtonStyle())
                Button("清空") {
                    appModel.translateInput = ""
                    appModel.translateOutput = ""
                    appModel.cleanedText = nil
                    appModel.translateError = nil
                    appModel.translateLookup = nil
                    appModel.translateLookupInfo = nil
                    appModel.translateCollected = false
                    appModel.translateDocumentName = nil
                }
                .buttonStyle(GhostButtonStyle())
            }
            ZStack(alignment: .topLeading) {
                if appModel.translateInput.isEmpty {
                    Text("输入单词、短语或句子；单词将展示词根词缀、例句、语法与英美读音…")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 9)
                        .padding(.leading, 6)
                        .allowsHitTesting(false)
                }
                SourceTextEditor(text: $appModel.translateInput) {
                        appModel.translateCurrent()
                    }
                    .accessibilityLabel("原文输入框")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.content)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))

            HStack {
                Text("\(appModel.translateInput.count) 字符")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                if appModel.translateInput.count > 10000 {
                    Text("· 内容较长，建议分段翻译")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.warning)
                }
                Spacer()
                Button {
                    appModel.translateCurrent()
                } label: {
                    HStack(spacing: 6) {
                        if appModel.isTranslating {
                            ProgressView().controlSize(.small)
                        }
                        Text("翻译")
                        Text("⌘↩")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(appModel.translateInput.trimmed.isEmpty || appModel.isTranslating)
            }

        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.content)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
    }

    // MARK: - Target

    private var targetPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("译文与单词详解")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Text(pairTitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                Button {
                    let isWord = PanelViewModel.isWordLike(appModel.translateInput)
                    let context = isWord
                        ? (appModel.translateEntry?.definitionZH ?? "")
                        : appModel.translateOutput
                    appModel.presentAIAssistant(task: isWord ? .wordExplanation : .explainContext,
                                                input: appModel.translateInput,
                                                context: context)
                } label: {
                    Label("AI 助手", systemImage: "sparkles")
                }
                .buttonStyle(GhostButtonStyle())
                if !appModel.translateOutput.isEmpty {
                    if !PanelViewModel.isWordLike(appModel.translateInput) {
                        Button {
                            Task { await appModel.saveTranslatedSentence() }
                        } label: {
                            Label("收藏句子", systemImage: "bookmark")
                        }
                        .buttonStyle(GhostButtonStyle())
                    }

                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(appModel.translateOutput, forType: .string)
                        appModel.showToast("已复制译文")
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(GhostButtonStyle())

                    Button {
                        appModel.speech.speak(text: appModel.translateOutput, language: appModel.translatePair.target)
                    } label: {
                        Label("朗读", systemImage: "speaker.wave.2")
                    }
                    .buttonStyle(GhostButtonStyle())
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if appModel.translateInput.trimmed.isEmpty && appModel.translateOutput.isEmpty && appModel.translateLookup == nil && !appModel.isTranslating {
                        idleState
                    } else if let entry = appModel.translateEntry {
                        WordStudyPanel(entry: entry)
                        if !appModel.translateOutput.isEmpty {
                            DisclosureGroup("查看机器翻译") {
                                Text(appModel.translateOutput)
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineSpacing(4)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, 6)
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(12)
                            .background(Theme.content)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
                        }
                    } else {
                        translationBlock
                        enrichmentBlock
                    }
                }
                .padding(.bottom, 8)
            }
            .frame(minHeight: 200)
            .background(Theme.windowBackground.opacity(0.35))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))

            HStack {
                Text(appModel.translationAvailabilityText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                Spacer()
                if appModel.isTranslating {
                    Text("正在使用设备端语言包翻译…")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .padding(14)
        .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.content)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
    }

    private var idleState: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(Theme.accent)
                Text("开始翻译或查词")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
            }
            HStack(spacing: 8) {
                quickChip("⌥D 划词取词", "text.cursor")
                quickChip("⌥⇧D 截图 OCR", "viewfinder")
                quickChip("⌥V 剪贴板", "doc.on.clipboard")
                quickChip("导入文档", "doc.badge.plus")
            }
            if !appModel.recentLookups.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Text("最近查词")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                        Text("\(appModel.recentLookups.count)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                        Spacer(minLength: 0)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: .infinity), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                        ForEach(appModel.recentLookups, id: \.self) { word in
                            Button {
                                appModel.openRecentLookup(word)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(Theme.accent.opacity(0.85))
                                    Text(word)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(Theme.accent)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                                .background(Theme.accentSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.accent.opacity(0.12), lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                            .help(word)
                            .accessibilityLabel("查询最近查过的单词 \(word)")
                        }
                    }
                }
            }
            if !appModel.translationHistory.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("最近翻译")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    ForEach(appModel.translationHistory.prefix(3)) { item in
                        Button { appModel.applyHistoryItem(item) } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.textTertiary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.sourceText.replacingOccurrences(of: "\n", with: " "))
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    Text(item.resultText.replacingOccurrences(of: "\n", with: " "))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.content)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.content)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
    }

    private func quickChip(_ title: String, _ icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10.5))
            Text(title).font(.system(size: 11.5))
        }
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Theme.fill)
        .clipShape(Capsule())
    }

    private var translationBlock: some View {
        Group {
            if appModel.translateOutput.isEmpty && !appModel.isTranslating {
                VStack(spacing: 8) {
                    Image(systemName: "character.book.closed")
                        .font(.system(size: 24))
                        .foregroundStyle(Theme.textTertiary)
                    Text("译文将显示在这里")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textTertiary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 46)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if appModel.isTranslating && appModel.translateOutput.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在翻译…")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    if !appModel.translateOutput.isEmpty {
                        Text(appModel.translateOutput)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.textPrimary)
                            .lineSpacing(5)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.content)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
            }
        }
    }

    @ViewBuilder
    private var enrichmentBlock: some View {
        if let entry = appModel.translateEntry {
            WordStudyPanel(entry: entry)
        } else if appModel.translateEnrichmentLoading {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在加载词典详解…")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.content)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
        } else if let lookup = appModel.translateLookup, let system = lookup.systemDefinition, !system.isEmpty {
            systemDefinitionCard(system)
        } else if let lookup = appModel.translateLookup, lookup.entry == nil, !appModel.translateInput.trimmed.isEmpty, appModel.translatePair == .enToZh {
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .foregroundStyle(Theme.textTertiary)
                Text("本地词库暂未收录该词，已使用设备端翻译；可尝试词典中心或更换输入。")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Theme.content)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
        } else if !PanelViewModel.isWordLike(appModel.translateInput), !appModel.translateOutput.isEmpty, let analysis = appModel.sentenceAnalysis {
            SentenceAnalysisCard(analysis: analysis, onSelectKeyword: { word in
                appModel.translateInput = word
                appModel.translateCurrent()
            })
        }
    }

    private func systemDefinitionCard(_ raw: String) -> some View {
        let groups = DictionaryDefinitionFormatter.parseSystemDefinition(raw)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "text.book.closed")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.accent)
                Text("系统词典")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 0)
            }
            if groups.isEmpty {
                Text(raw)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            } else {
                DefinitionListView(groups: groups, maxSensesPerGroup: 6)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.content)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
    }

    private func splitHandle(totalHeight: CGFloat, currentHeight: CGFloat) -> some View {
        let minSource: CGFloat = 96
        let minTarget: CGFloat = 220
        let handleHeight: CGFloat = 14
        let maxSource = max(minSource, totalHeight - minTarget - handleHeight)
        return ZStack {
            Color.clear
            Capsule()
                .fill(Theme.textTertiary.opacity(0.35))
                .frame(width: 44, height: 4)
        }
        .frame(height: handleHeight)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                NSCursor.resizeUpDown.push()
            } else {
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    let start = dragStartHeight ?? currentHeight
                    if dragStartHeight == nil { dragStartHeight = start }
                    liveSourceHeight = min(max(start + value.translation.height, minSource), maxSource)
                }
                .onEnded { _ in
                    let final = min(max(liveSourceHeight ?? currentHeight, minSource), maxSource)
                    liveSourceHeight = nil
                    dragStartHeight = nil
                    let ratio = totalHeight > 0 ? final / totalHeight : 0.24
                    appModel.updatePrefs { $0.translateSourceRatio = min(max(ratio, 0.15), 0.55) }
                }
        )
        .onTapGesture(count: 2) {
            liveSourceHeight = nil
            appModel.updatePrefs { $0.translateSourceRatio = 0.24 }
            appModel.showToast("原文区高度已重置")
        }
        .accessibilityLabel("拖动调整原文区高度，双击重置")
        .accessibilityHint("上下拖动调整上方原文输入区高度，松开后自动记住")
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
            Text("文本仅在本机处理；词典、例句、发音与微课均在本地生成，不收集任何内容。AI 助手为可选外部能力，仅在你确认后发送。")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(2)
            Spacer()
        }
    }
}
