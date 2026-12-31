import SwiftUI
import AppKit
import UniformTypeIdentifiers
import LexiFlowCore

/// 翻译中心（默认首页 · 上下分栏结构）：
/// 上方为原文输入与语向控制区（支持拖拽调节高度与拖放文档），下方为译文 / 单词详解 / 逐句对照区。
struct TranslateView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var dragStartHeight: CGFloat?
    @State private var liveSourceHeight: CGFloat?
    @State private var isHandleHovered = false
    @State private var showDocumentImporter = false
    @State private var isDropTargeted = false
    @State private var swapRotation: Double = 0
    @State private var bilingualSentenceMode = true
    @State private var hoveredPairIdx: Int?
    @State private var dailyShowcaseEntry: WordEntry?
    @State private var sentenceCollocations: [WordCollocation] = []
    @State private var suggestions: [WordSuggestion] = []
    @State private var lastUserEditedText: String?
    @State private var inputHarperIssues: [RevisionIssue] = []
    @State private var selectedSuggestionIndex: Int? = nil
    @State private var suppressedSuggestText: String? = nil
    @State private var zhToEnWordGlosses: [String: String] = [:]

    private var documentTypes: [UTType] {
        var types: [UTType] = [.pdf, .plainText]
        if let markdown = UTType(filenameExtension: "md") { types.append(markdown) }
        if let docx = UTType(filenameExtension: "docx") { types.append(docx) }
        return types
    }

    private var autoPairLabel: String {
        let dir = appModel.translatePair == .enToZh ? "英→中" : "中→英"
        return appModel.prefs.autoTranslateDirection ? "自动 · \(dir)" : "自动"
    }

    private var inputModeLabel: String? {
        let text = appModel.translateInput.trimmed
        guard !text.isEmpty else { return nil }
        if PanelViewModel.isWordLike(text) { return "单词" }
        let sentenceEnds = text.filter { ".!?。！？".contains($0) }.count
        if text.count > 450 || sentenceEnds >= 3 { return "段落" }
        return "句子"
    }

    private var isMultiSentence: Bool {
        let src = (appModel.cleanedText?.text ?? appModel.translateInput).trimmed
        guard !src.isEmpty, !PanelViewModel.isWordLike(src) else { return false }
        return splitSentences(src).count >= 2 && splitSentences(appModel.translateOutput).count >= 2
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            if let error = appModel.translateError {
                LFInlineError(message: error, actionTitle: "重试") {
                    appModel.translateCurrent()
                }
            }

            GeometryReader { proxy in
                let totalHeight = proxy.size.height
                let handleHeight: CGFloat = 14
                let minSource: CGFloat = 132
                let minTarget: CGFloat = 260
                let maxSource = max(minSource, totalHeight - minTarget - handleHeight)
                let persistedRatio = CGFloat(min(max(appModel.prefs.translateSourceRatio, 0.16), 0.52))
                let baseHeight = min(max(totalHeight * persistedRatio, minSource), maxSource)
                let topHeight = min(max(liveSourceHeight ?? baseHeight, minSource), maxSource)

                VStack(spacing: 0) {
                    sourcePane
                        .frame(height: topHeight)
                    horizontalSplitHandle(totalHeight: totalHeight, currentHeight: topHeight, minSource: minSource, maxSource: maxSource)
                    targetPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, LFSpacing.xxl)
        .padding(.vertical, LFSpacing.xl)
        .frame(maxWidth: LFSpacing.dashboardMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LFColor.bgWindow)
        .task { await appModel.refreshRecentLookups() }
        .fileImporter(isPresented: $showDocumentImporter, allowedContentTypes: documentTypes) { result in
            switch result {
            case .success(let url):
                Task { await appModel.importDocument(url) }
            case .failure(let error):
                appModel.showToast("选择文档失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - Top Pane: Source Input

    private var sourcePane: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            // Compact Source Header (Language Bar + Mode + Utility Controls)
            HStack(spacing: LFSpacing.sm) {
                HStack(spacing: 2) {
                    languageSegment(title: autoPairLabel, active: appModel.prefs.autoTranslateDirection) {
                        appModel.updatePrefs { $0.autoTranslateDirection = true }
                        let t = appModel.translateInput.trimmed
                        if !t.isEmpty { appModel.translatePair = LanguagePair.detect(for: t) }
                    }
                    languageSegment(title: "英→中", active: !appModel.prefs.autoTranslateDirection && appModel.translatePair == .enToZh) {
                        appModel.updatePrefs { $0.autoTranslateDirection = false }
                        appModel.translatePair = .enToZh
                    }
                    languageSegment(title: "中→英", active: !appModel.prefs.autoTranslateDirection && appModel.translatePair == .zhToEn) {
                        appModel.updatePrefs { $0.autoTranslateDirection = false }
                        appModel.translatePair = .zhToEn
                    }
                }
                .padding(2)
                .background(LFColor.fill)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.segmentContainer, style: .continuous))

                LFIconButton(systemImage: "arrow.left.arrow.right", tooltip: "交换语言与译文", iconSize: 12) {
                    withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                        swapRotation += 180
                    }
                    appModel.swapTranslatePair()
                }
                .rotationEffect(.degrees(swapRotation))

                if let mode = inputModeLabel {
                    MetaChip(text: mode)
                }
                if let doc = appModel.translateDocumentName {
                    MetaChip(text: doc, tint: LFColor.accentSoftText, softBackground: LFColor.accentSoft)
                }

                Spacer(minLength: 4)

                LFIconButton(systemImage: "paperclip", tooltip: "导入文档（PDF / TXT / MD / DOCX）", iconSize: 13) {
                    showDocumentImporter = true
                }
                .disabled(appModel.isImportingDocument)

                historyMenu

                if !appModel.translateInput.isEmpty {
                    LFIconButton(systemImage: "xmark.circle", tooltip: "清空原文", iconSize: 13) {
                        clearTranslation()
                    }
                } else {
                    LFIconButton(systemImage: "doc.on.clipboard", tooltip: "粘贴剪贴板", iconSize: 13) {
                        appModel.pasteIntoSentenceInput()
                    }
                }
            }

            // Editor Area with Drag & Drop
            ZStack(alignment: .topLeading) {
                if appModel.translateInput.isEmpty {
                    Text("输入单词、短语或句子，按 ↩ 立即翻译（Shift+↩ 换行，支持拖入 PDF / TXT / MD / DOCX）")
                        .font(LFFont.bodyLarge(scale: scale))
                        .foregroundStyle(LFColor.textDisabled)
                        .padding(.top, 8)
                        .padding(.leading, 8)
                        .allowsHitTesting(false)
                }
                SourceTextEditor(
                    text: $appModel.translateInput,
                    onSubmit: {
                        if let idx = selectedSuggestionIndex, idx < suggestions.count {
                            applySuggestion(suggestions[idx])
                        } else {
                            suggestions = []
                            selectedSuggestionIndex = nil
                            appModel.translateCurrent()
                        }
                    },
                    onMoveDown: {
                        guard !suggestions.isEmpty else { return false }
                        if let cur = selectedSuggestionIndex {
                            selectedSuggestionIndex = (cur + 1) % suggestions.count
                        } else {
                            selectedSuggestionIndex = 0
                        }
                        return true
                    },
                    onMoveUp: {
                        guard !suggestions.isEmpty else { return false }
                        if let cur = selectedSuggestionIndex {
                            selectedSuggestionIndex = (cur - 1 + suggestions.count) % suggestions.count
                        } else {
                            selectedSuggestionIndex = suggestions.count - 1
                        }
                        return true
                    },
                    onEscape: {
                        guard !suggestions.isEmpty else { return false }
                        suggestions = []
                        selectedSuggestionIndex = nil
                        return true
                    },
                    onUserEdit: { edited in
                        lastUserEditedText = edited
                    }
                )
                .accessibilityLabel("原文输入框")

                if isDropTargeted {
                    VStack(spacing: LFSpacing.xs) {
                        Image(systemName: "doc.badge.plus")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(LFColor.accent)
                        Text("松开以导入文档")
                            .font(LFFont.callout(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.accentSoftText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LFColor.accentSoft.opacity(0.92))
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                            .strokeBorder(LFColor.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                handleFileDrop(providers)
            }
            .task(id: appModel.translateInput) {
                await handleLiveInputChange()
            }
            .task(id: appModel.translateInput) {
                await runInputHarperSpellCheck()
            }

            // 离线拼写/语法实时提示条（本地 Harper <10ms，有错才显示）
            if !inputHarperIssues.isEmpty {
                HStack(spacing: LFSpacing.xs) {
                    Image(systemName: "checkmark.bubble.fill")
                        .font(LFFont.caption(scale: scale))
                        .foregroundStyle(LFColor.warning)
                    Text("拼写/语法：")
                        .font(LFFont.caption(scale: scale, weight: .semibold))
                        .foregroundStyle(LFColor.textSecondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: LFSpacing.xs) {
                            ForEach(inputHarperIssues.prefix(4)) { issue in
                                if let rep = issue.replacements.first {
                                    Button {
                                        lastUserEditedText = nil
                                        appModel.translateInput = RevisionEngine.apply(issue: issue, replacement: rep, to: appModel.translateInput)
                                        appModel.translateCurrent()
                                    } label: {
                                        HStack(spacing: 3) {
                                            Text(issue.originalText)
                                                .strikethrough(true, color: LFColor.danger)
                                                .foregroundStyle(LFColor.danger)
                                            Text("→")
                                                .foregroundStyle(LFColor.textTertiary)
                                            Text(rep)
                                                .fontWeight(.semibold)
                                                .foregroundStyle(LFColor.success)
                                        }
                                        .font(LFFont.caption(scale: scale))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(LFColor.surface)
                                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .help(issue.message)
                                }
                            }
                        }
                    }
                    if inputHarperIssues.filter({ !$0.replacements.isEmpty }).count > 1 {
                        Button("一键修正") {
                            lastUserEditedText = nil
                            appModel.translateInput = RevisionEngine.applyAll(issues: inputHarperIssues, to: appModel.translateInput)
                            appModel.translateCurrent()
                        }
                        .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                    }
                }
                .padding(.horizontal, LFSpacing.md)
                .padding(.vertical, 5)
                .background(LFColor.tint(LFColor.warning, .subtle))
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
            }

            // Inline Text Cleaning Banner (if triggered)
            if let cleaned = appModel.cleanedText, cleaned.wasCleaned {
                HStack(spacing: 6) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 11))
                        .foregroundStyle(LFColor.info)
                    Text("已自动清洗：\(cleaned.summary)")
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.info)
                        .lineLimit(1)
                    Spacer()
                    Button("撤销清洗") {
                        appModel.undoTextCleaning()
                    }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                }
            }

            // Compact Source Footer
            HStack(spacing: LFSpacing.sm) {
                Text("\(appModel.translateInput.count) 字符")
                    .font(LFFont.caption(scale: scale, weight: .regular).monospacedDigit())
                    .foregroundStyle(appModel.translateInput.count > 10000 ? LFColor.warning : LFColor.textTertiary)

                if appModel.translateInput.count > 10000 {
                    Text("内容较长，建议分段")
                        .font(LFFont.caption(scale: scale, weight: .medium))
                        .foregroundStyle(LFColor.warning)
                }

                Image(systemName: "lock.shield")
                    .font(.system(size: 11))
                    .foregroundStyle(LFColor.textTertiary)
                    .help("文本仅在本机处理；离线词典、发音与设备端翻译不收集任何内容。")

                Spacer(minLength: 4)

                Button {
                    appModel.translateCurrent()
                } label: {
                    HStack(spacing: 6) {
                        if appModel.isTranslating {
                            ProgressView().controlSize(.small)
                        }
                        Text("翻译")
                        LFKeycap(text: "⌘↩", onAccent: true)
                    }
                }
                .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(appModel.translateInput.trimmed.isEmpty || appModel.isTranslating)
            }
        }
        .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    // MARK: - Horizontal Split Handle

    private func horizontalSplitHandle(totalHeight: CGFloat, currentHeight: CGFloat, minSource: CGFloat, maxSource: CGFloat) -> some View {
        ZStack {
            Color.clear
            Capsule()
                .fill(isHandleHovered || liveSourceHeight != nil ? LFColor.accent : LFColor.borderDefault)
                .frame(width: isHandleHovered || liveSourceHeight != nil ? 56 : 44, height: 4)
                .animation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion), value: isHandleHovered)
        }
        .frame(height: 14)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHandleHovered = hovering
            if hovering { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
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
                    let ratio = totalHeight > 0 ? final / totalHeight : 0.26
                    appModel.updatePrefs { $0.translateSourceRatio = Double(min(max(ratio, 0.16), 0.52)) }
                }
        )
        .onTapGesture(count: 2) {
            liveSourceHeight = nil
            appModel.updatePrefs { $0.translateSourceRatio = 0.26 }
            appModel.showToast("已重置原文区高度")
        }
        .help("上下拖动调节原文区高度，双击恢复默认")
        .accessibilityLabel("拖动调节原文区高度，双击重置")
    }

    // MARK: - Bottom Pane: Result & Word Study

    private var isSingleEnglishWord: Bool {
        let text = appModel.translateInput.trimmed
        return !text.isEmpty && appModel.translatePair == .enToZh && PanelViewModel.isWordLike(text) && !text.contains(" ")
    }

    private var targetPane: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            // Target Bar
            HStack(spacing: LFSpacing.sm) {
                Text(isSingleEnglishWord ? "单词详解" : "译文")
                    .font(LFFont.callout(scale: scale, weight: .semibold))
                    .foregroundStyle(LFColor.textSecondary)

                if !isSingleEnglishWord {
                    // 多词 / 句子 / 中译英模式：Google / Baidu / 本机 三源独立结果切换
                    HStack(spacing: 2) {
                        ForEach(TranslationEngineMode.allCases) { tab in
                            languageSegment(title: tab.shortTitle, active: appModel.activeResultTab == tab) {
                                appModel.selectResultTab(tab)
                            }
                        }
                    }
                    .padding(2)
                    .background(LFColor.fill)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.segmentContainer, style: .continuous))
                }

                if isMultiSentence && !isSingleEnglishWord && appModel.activeResultTab == .local {
                    HStack(spacing: 2) {
                        languageSegment(title: "逐句对照", active: bilingualSentenceMode) { bilingualSentenceMode = true }
                        languageSegment(title: "整段", active: !bilingualSentenceMode) { bilingualSentenceMode = false }
                    }
                    .padding(2)
                    .background(LFColor.fill)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.segmentContainer, style: .continuous))
                }

                Spacer()

                if !appModel.translateOutput.isEmpty {
                    LFIconButton(systemImage: "speaker.wave.2", tooltip: "朗读译文", iconSize: 14) {
                        appModel.speech.speak(text: appModel.translateOutput, language: appModel.translatePair.target)
                    }
                    LFIconButton(systemImage: "doc.on.doc", tooltip: "复制译文", iconSize: 14) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(appModel.translateOutput, forType: .string)
                        appModel.showToast("已复制译文")
                    }
                    if !PanelViewModel.isWordLike(appModel.translateInput) {
                        LFIconButton(systemImage: "bookmark", tooltip: "收藏句子", iconSize: 14) {
                            Task { await appModel.saveTranslatedSentence() }
                        }
                    }
                }

                Button {
                    let isWord = PanelViewModel.isWordLike(appModel.translateInput)
                    let context = isWord ? (appModel.translateEntry?.definitionZH ?? "") : appModel.translateOutput
                    appModel.presentAIAssistant(
                        task: isWord ? .wordExplanation : .explainContext,
                        input: appModel.translateInput,
                        context: context
                    )
                } label: {
                    Label("AI 助手", systemImage: "sparkles")
                }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            }

            // Result Content（单单词：综合 / 本机；多词句子：Google / Baidu / 本机）
            if appModel.translateInput.trimmed.isEmpty && appModel.translateOutput.isEmpty && appModel.translateLookup == nil && !appModel.isTranslating {
                ScrollView {
                    idleTargetState
                        .padding(.bottom, LFSpacing.lg)
                }
            } else if isSingleEnglishWord {
                if let entry = appModel.translateEntry {
                    WordStudyPanel(entry: entry) {
                        EmptyView()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        aggregatedWordPage
                            .padding(.bottom, LFSpacing.lg)
                    }
                }
            } else {
                switch appModel.activeResultTab {
                case .google:
                    ScrollView {
                        googleResultPage
                            .padding(.bottom, LFSpacing.lg)
                    }
                case .baidu:
                    ScrollView {
                        baiduResultPage
                            .padding(.bottom, LFSpacing.lg)
                    }
                case .local:
                    ScrollView {
                        sentenceResultArea
                            .padding(.bottom, LFSpacing.lg)
                    }
                }
            }
        }
        .overlay(alignment: .topLeading) {
            if !suggestions.isEmpty {
                let typedPrefix = appModel.translateInput.trimmed
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(suggestions.enumerated()), id: \.element.id) { idx, item in
                        let isSelected = selectedSuggestionIndex == idx
                        Button {
                            applySuggestion(item)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                                Text(highlightedSuggestionWord(item.word, prefix: typedPrefix, isSelected: isSelected))
                                    .font(LFFont.callout(scale: scale))
                                    .lineLimit(1)
                                if !item.gloss.isEmpty {
                                    Text(item.gloss)
                                        .font(LFFont.footnote(scale: scale))
                                        .foregroundStyle(LFColor.textTertiary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                if isSelected {
                                    Text("↩")
                                        .font(LFFont.caption(scale: scale, weight: .semibold))
                                        .foregroundStyle(LFColor.accent)
                                }
                            }
                            .padding(.horizontal, LFSpacing.md)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(isSelected ? LFColor.accentSoft : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(LFSpacing.sm)
                .background(LFColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous)
                        .stroke(LFColor.borderSubtle, lineWidth: 1)
                )
                .shadow(color: LFColor.borderDefault, radius: 12, x: 0, y: 6)
            }
        }
    }

    // MARK: - Aggregated 5-Source Word Page (FreeDict + Datamuse + Google + Youdao + Bing)

    private var aggregatedWordPage: some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            if appModel.isLoadingAggregated {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    LFSkeletonBlock(width: 160, height: 24)
                    LFSkeletonBlock(height: 16)
                    LFSkeletonBlock(width: 240, height: 16)
                }
                .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
            } else if let detail = appModel.aggregatedWord {
                // 1. 词头 + 来源徽标 + 音标发音
                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    HStack(alignment: .center, spacing: LFSpacing.sm) {
                        Text(detail.word)
                            .font(LFFont.wordHero(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            appModel.speech.speak(text: detail.word, language: "en-US", accent: "us")
                        } label: {
                            Label("US", systemImage: "speaker.wave.2.fill")
                        }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))

                        Button {
                            appModel.speech.speak(text: detail.word, language: "en-GB", accent: "uk")
                        } label: {
                            Label("UK", systemImage: "speaker.wave.2.fill")
                        }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                    }

                    HStack(spacing: LFSpacing.sm) {
                        if let us = detail.phoneticUS, !us.isEmpty {
                            Text("美 /\(us)/")
                                .font(LFFont.footnote(scale: scale))
                                .foregroundStyle(LFColor.textSecondary)
                        }
                        if let uk = detail.phoneticUK, !uk.isEmpty {
                            Text("英 /\(uk)/")
                                .font(LFFont.footnote(scale: scale))
                                .foregroundStyle(LFColor.textSecondary)
                        }
                    }

                    if !detail.activeSources.isEmpty {
                        HStack(spacing: LFSpacing.xs) {
                            Text("已聚合去重：")
                                .font(LFFont.caption(scale: scale))
                                .foregroundStyle(LFColor.textTertiary)
                            ForEach(detail.activeSources, id: \.self) { src in
                                Text(src)
                                    .font(LFFont.caption(scale: scale, weight: .semibold))
                                    .foregroundStyle(LFColor.accent)
                                    .padding(.horizontal, LFSpacing.xs)
                                    .padding(.vertical, 2)
                                    .background(LFColor.accentSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous))
                            }
                        }
                    }
                }
                .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)

                // 2. 中文释义（去重）
                if !detail.zhDefinitions.isEmpty || (detail.primaryTranslationZH?.isEmpty == false) {
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        LFSectionHeader(title: "中文释义", count: detail.zhDefinitions.count)
                        if detail.zhDefinitions.isEmpty, let primary = detail.primaryTranslationZH {
                            Text(primary)
                                .font(LFFont.bodyLarge(scale: scale))
                                .foregroundStyle(LFColor.textPrimary)
                                .textSelection(.enabled)
                        } else {
                            ForEach(Array(detail.zhDefinitions.enumerated()), id: \.offset) { _, item in
                                HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                                    if !item.pos.isEmpty {
                                        Text(item.pos)
                                            .font(LFFont.caption(scale: scale, weight: .semibold))
                                            .foregroundStyle(LFColor.accent)
                                    }
                                    Text(item.text)
                                        .font(LFFont.body(scale: scale))
                                        .foregroundStyle(LFColor.textPrimary)
                                        .textSelection(.enabled)
                                    Spacer(minLength: 4)
                                    Text(item.source)
                                        .font(LFFont.caption(scale: scale))
                                        .foregroundStyle(LFColor.textTertiary)
                                }
                            }
                        }
                    }
                    .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
                }

                // 3. 英文权威释义（去重）
                if !detail.enDefinitions.isEmpty {
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        LFSectionHeader(title: "英文权威释义", count: detail.enDefinitions.count)
                        ForEach(Array(detail.enDefinitions.enumerated()), id: \.offset) { idx, item in
                            HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                                Text("\(idx + 1).")
                                    .font(LFFont.footnote(scale: scale))
                                    .foregroundStyle(LFColor.textTertiary)
                                Text(item.pos.isEmpty ? item.text : "[\(item.pos)] \(item.text)")
                                    .font(LFFont.callout(scale: scale))
                                    .foregroundStyle(LFColor.textPrimary)
                                    .textSelection(.enabled)
                                Spacer(minLength: 4)
                                Text(item.source)
                                    .font(LFFont.caption(scale: scale))
                                    .foregroundStyle(LFColor.textTertiary)
                            }
                        }
                    }
                    .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
                }

                // 4. 词语搭配（Datamuse + 有道 + Bing 去重）
                if !detail.collocations.isEmpty {
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        LFSectionHeader(title: "高频词语搭配", count: detail.collocations.count)
                        ForEach(Array(detail.collocations.enumerated()), id: \.offset) { _, item in
                            HStack(spacing: LFSpacing.sm) {
                                Button {
                                    appModel.lookupRelatedWord(item.phrase)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.phrase)
                                            .font(LFFont.callout(scale: scale, weight: .medium))
                                            .foregroundStyle(LFColor.textPrimary)
                                        if !item.translation.isEmpty {
                                            Text(item.translation)
                                                .font(LFFont.footnote(scale: scale))
                                                .foregroundStyle(LFColor.textSecondary)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                                Text(item.source)
                                    .font(LFFont.caption(scale: scale))
                                    .foregroundStyle(LFColor.textTertiary)
                            }
                            if item.phrase != detail.collocations.last?.phrase {
                                Divider().overlay(LFColor.borderSubtle)
                            }
                        }
                    }
                    .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
                }

                // 5. 同义词 / 反义词 / 同根词家族
                if !detail.synonyms.isEmpty || !detail.antonyms.isEmpty || !detail.cognates.isEmpty {
                    VStack(alignment: .leading, spacing: LFSpacing.md) {
                        LFSectionHeader(title: "同义词与同根扩展")
                        if !detail.synonyms.isEmpty {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: LFSpacing.xs, alignment: .leading)], alignment: .leading, spacing: LFSpacing.xs) {
                                ForEach(detail.synonyms, id: \.self) { syn in
                                    Button {
                                        appModel.lookupRelatedWord(syn)
                                    } label: {
                                        Text(syn)
                                            .font(LFFont.footnote(scale: scale, weight: .medium))
                                            .foregroundStyle(LFColor.textPrimary)
                                            .padding(.horizontal, LFSpacing.sm)
                                            .padding(.vertical, 4)
                                            .background(LFColor.accentSoft)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if !detail.cognates.isEmpty {
                            Divider().overlay(LFColor.borderSubtle)
                            ForEach(Array(detail.cognates.enumerated()), id: \.offset) { _, cog in
                                Button {
                                    appModel.lookupRelatedWord(cog.word)
                                } label: {
                                    HStack(spacing: LFSpacing.sm) {
                                        Text(cog.pos)
                                            .font(LFFont.caption(scale: scale, weight: .semibold))
                                            .foregroundStyle(LFColor.accent)
                                        Text(cog.word)
                                            .font(LFFont.callout(scale: scale, weight: .medium))
                                            .foregroundStyle(LFColor.textPrimary)
                                        Text(cog.translation)
                                            .font(LFFont.footnote(scale: scale))
                                            .foregroundStyle(LFColor.textSecondary)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
                }

                // 6. 双语与官方例句（有道 + FreeDict + Google 去重）
                if !detail.examples.isEmpty {
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        LFSectionHeader(title: "例句", count: detail.examples.count)
                        ForEach(Array(detail.examples.enumerated()), id: \.offset) { idx, ex in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("\(idx + 1). \(ex.en)")
                                        .font(LFFont.callout(scale: scale))
                                        .foregroundStyle(LFColor.textPrimary)
                                        .textSelection(.enabled)
                                    Spacer(minLength: 4)
                                    Text(ex.source)
                                        .font(LFFont.caption(scale: scale))
                                        .foregroundStyle(LFColor.textTertiary)
                                }
                                if !ex.zh.isEmpty {
                                    Text(ex.zh)
                                        .font(LFFont.footnote(scale: scale))
                                        .foregroundStyle(LFColor.textSecondary)
                                        .textSelection(.enabled)
                                }
                            }
                            if ex.en != detail.examples.last?.en {
                                Divider().overlay(LFColor.borderSubtle)
                            }
                        }
                    }
                    .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
                }
            } else if let err = appModel.aggregatedError {
                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    LFInlineError(message: err, isWarning: true, actionTitle: "重试") {
                        let word = appModel.translateInput.trimmed
                        guard !word.isEmpty else { return }
                        Task { await appModel.loadAggregatedWord(for: word, token: appModel.translateLookupToken, forceRefresh: true) }
                    }
                }
            }
        }
    }

    // MARK: - Google Dedicated Result Page

    private var googleResultPage: some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            if appModel.isLoadingGoogle {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    LFSkeletonBlock(width: 140, height: 22)
                    LFSkeletonBlock(height: 16)
                    LFSkeletonBlock(width: 240, height: 16)
                }
                .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
            } else if let res = appModel.googleResult {
                let isShortZhToEn = appModel.translatePair == .zhToEn && appModel.translateInput.trimmed.count <= 12
                let candidates = isShortZhToEn ? extractZhToEnCandidates(from: res) : []

                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    HStack {
                        Text("出自：Google 免费翻译")
                            .font(LFFont.caption(scale: scale, weight: .semibold))
                            .foregroundStyle(LFColor.accent)
                            .padding(.horizontal, LFSpacing.xs)
                            .padding(.vertical, 2)
                            .background(LFColor.accentSoft)
                            .clipShape(RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous))
                        Spacer()
                    }

                    // 主译词/译文 + 发音与复制
                    HStack(alignment: .center, spacing: LFSpacing.sm) {
                        Text(res.text)
                            .font(isShortZhToEn ? LFFont.wordMedium(scale: scale) : LFFont.bodyLarge(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                            .textSelection(.enabled)
                        Spacer(minLength: 4)
                        if appModel.translatePair == .zhToEn {
                            Button {
                                appModel.speech.speak(text: res.text, language: "en-GB", accent: "uk")
                            } label: {
                                Label("英", systemImage: "speaker.wave.2")
                            }
                            .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                            .help("英式发音")

                            Button {
                                appModel.speech.speak(text: res.text, language: "en-US", accent: "us")
                            } label: {
                                Label("美", systemImage: "speaker.wave.2")
                            }
                            .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                            .help("美式发音")
                        }
                        LFIconButton(systemImage: "doc.on.doc", tooltip: "复制译文", size: 26, iconSize: 12) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(res.text, forType: .string)
                            appModel.showToast("已复制译文")
                        }
                    }

                    // 中译英简明释义列表（每个英文单词可点击播放发音 + 点击查详情 + 展示中文释义）
                    if isShortZhToEn, !candidates.isEmpty {
                        Divider().overlay(LFColor.borderSubtle)
                        LFSectionHeader(title: "简明释义", count: candidates.count)
                        VStack(alignment: .leading, spacing: LFSpacing.md) {
                            ForEach(candidates, id: \.self) { word in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: LFSpacing.xs) {
                                        Button {
                                            appModel.lookupRelatedWord(word)
                                        } label: {
                                            Text(word)
                                                .font(LFFont.callout(scale: scale, weight: .semibold))
                                                .foregroundStyle(LFColor.accent)
                                        }
                                        .buttonStyle(.plain)
                                        .help("查看「\(word)」详细释义")

                                        Button {
                                            appModel.speech.speak(text: word, language: "en-US", accent: "us")
                                        } label: {
                                            Image(systemName: "speaker.wave.2")
                                                .font(LFFont.caption(scale: scale))
                                                .foregroundStyle(LFColor.textSecondary)
                                                .padding(4)
                                                .background(LFColor.fill)
                                                .clipShape(Circle())
                                        }
                                        .buttonStyle(.plain)
                                        .help("播放「\(word)」美式发音")

                                        Spacer(minLength: 0)
                                    }

                                    if let gloss = zhToEnWordGlosses[word.normalizedWordKey], !gloss.isEmpty {
                                        Text(gloss)
                                            .font(LFFont.footnote(scale: scale))
                                            .foregroundStyle(LFColor.textSecondary)
                                            .lineLimit(2)
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                        }
                    } else if !res.alternatives.isEmpty {
                        Divider().overlay(LFColor.borderSubtle)
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(res.alternatives, id: \.self) { alt in
                                Text(alt)
                                    .font(LFFont.callout(scale: scale))
                                    .foregroundStyle(LFColor.textSecondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
                .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
                .task(id: res.text) {
                    guard isShortZhToEn, !candidates.isEmpty, let dict = appModel.dictionaryStore else { return }
                    zhToEnWordGlosses = await dict.glosses(for: candidates)
                }

                if !res.googleDefinitions.isEmpty {
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        LFSectionHeader(title: "英文权威定义")
                        ForEach(res.googleDefinitions, id: \.self) { def in
                            Text(def)
                                .font(LFFont.callout(scale: scale))
                                .foregroundStyle(LFColor.textPrimary)
                                .textSelection(.enabled)
                        }
                    }
                    .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
                }

                if !res.googleSynonyms.isEmpty {
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        LFSectionHeader(title: "同义词", count: res.googleSynonyms.count)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: LFSpacing.xs, alignment: .leading)], alignment: .leading, spacing: LFSpacing.xs) {
                            ForEach(res.googleSynonyms, id: \.self) { syn in
                                Button {
                                    appModel.lookupRelatedWord(syn)
                                } label: {
                                    Text(syn)
                                        .font(LFFont.footnote(scale: scale, weight: .medium))
                                        .foregroundStyle(LFColor.textPrimary)
                                        .padding(.horizontal, LFSpacing.sm)
                                        .padding(.vertical, 4)
                                        .background(LFColor.accentSoft)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
                }

                if !res.googleExamples.isEmpty {
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        LFSectionHeader(title: "Google 官方例句", count: res.googleExamples.count)
                        ForEach(Array(res.googleExamples.enumerated()), id: \.offset) { idx, ex in
                            Text("\(idx + 1). \(ex)")
                                .font(LFFont.callout(scale: scale))
                                .foregroundStyle(LFColor.textPrimary)
                                .textSelection(.enabled)
                        }
                    }
                    .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
                }
            } else if let err = appModel.googleError {
                LFInlineError(message: "Google 翻译暂不可用：\(err)", isWarning: true, actionTitle: "重试") {
                    appModel.retryActiveResultTab()
                }
            }
        }
    }

    // MARK: - Baidu Dedicated Result Page

    private var baiduResultPage: some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            if appModel.isLoadingBaidu {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    LFSkeletonBlock(width: 140, height: 22)
                    LFSkeletonBlock(height: 16)
                }
                .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
            } else if let res = appModel.baiduResult {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    HStack {
                        Text("出自：百度翻译 API")
                            .font(LFFont.caption(scale: scale, weight: .semibold))
                            .foregroundStyle(LFColor.accent)
                            .padding(.horizontal, LFSpacing.xs)
                            .padding(.vertical, 2)
                            .background(LFColor.accentSoft)
                            .clipShape(RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous))
                        Spacer()
                    }
                    Text(res.text)
                        .font(LFFont.bodyLarge(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                        .lfBodyLargeLineSpacing()
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
            } else if let err = appModel.baiduError {
                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    LFInlineError(message: err, isWarning: true, actionTitle: "重试") {
                        appModel.retryActiveResultTab()
                    }
                    if appModel.prefs.baiduAppID.trimmed.isEmpty {
                        Button("前往设置填写百度 APP ID") {
                            appModel.openSettings()
                        }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                    }
                }
            }
        }
    }

    // MARK: - Idle State

    private var idleTargetState: some View {
        VStack(alignment: .leading, spacing: LFSpacing.xl) {
            if !appModel.recentLookups.isEmpty {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    LFSectionHeader(title: "最近查词", count: appModel.recentLookups.count)
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 150, maximum: .infinity), spacing: LFSpacing.sm, alignment: .leading)],
                        alignment: .leading,
                        spacing: LFSpacing.sm
                    ) {
                        ForEach(appModel.recentLookups, id: \.self) { word in
                            Button {
                                appModel.openRecentLookup(word)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 11))
                                        .foregroundStyle(LFColor.accent)
                                    Text(word)
                                        .font(LFFont.callout(scale: scale, weight: .medium))
                                        .foregroundStyle(LFColor.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, LFSpacing.md)
                                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                                .background(LFColor.surface)
                                .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                                        .stroke(LFColor.borderSubtle, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .help(word)
                            .accessibilityLabel("查询最近查过的单词 \(word)")
                        }
                    }
                }
            }

            if !appModel.translationHistory.isEmpty {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    LFSectionHeader(title: "最近翻译")
                    VStack(spacing: LFSpacing.sm) {
                        ForEach(appModel.translationHistory.prefix(4)) { item in
                            Button {
                                appModel.applyHistoryItem(item)
                            } label: {
                                HStack(spacing: LFSpacing.md) {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.system(size: 13))
                                        .foregroundStyle(LFColor.textTertiary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.sourceText.replacingOccurrences(of: "\n", with: " "))
                                            .font(LFFont.callout(scale: scale, weight: .medium))
                                            .foregroundStyle(LFColor.textPrimary)
                                            .lineLimit(1)
                                        Text(item.resultText.replacingOccurrences(of: "\n", with: " "))
                                            .font(LFFont.footnote(scale: scale))
                                            .foregroundStyle(LFColor.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, LFSpacing.md)
                                .frame(height: 50)
                                .background(LFColor.surface)
                                .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                                        .stroke(LFColor.borderSubtle, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if let showcase = dailyShowcaseEntry {
                dailyShowcaseCard(entry: showcase)
            }

            if appModel.recentLookups.isEmpty && appModel.translationHistory.isEmpty {
                LFEmptyState(
                    systemImage: "character.book.closed",
                    title: "输入单词或句子开始翻译",
                    message: "查单词自动展示释义、例句、词根与近反义词；译长句支持逐句对照与点词速查。"
                )
            }
        }
        .task {
            await loadDailyShowcase()
        }
    }

    private func dailyShowcaseCard(entry: WordEntry) -> some View {
        let roots = LFRootFormula.merged(dictionaryRoots: entry.dictionaryRoots, word: entry.word)
        let topCollocs = Array(entry.collocationItems.prefix(2))
        return HStack(alignment: .top, spacing: LFSpacing.lg) {
            VStack(alignment: .leading, spacing: LFSpacing.sm) {
                HStack(spacing: LFSpacing.xs) {
                    Text("今日一词")
                        .font(LFFont.caption(scale: scale, weight: .semibold))
                        .foregroundStyle(LFColor.accent)
                        .padding(.horizontal, LFSpacing.xs)
                        .padding(.vertical, 2)
                        .background(LFColor.accentSoft)
                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous))
                    if let phonetic = entry.phoneticUS ?? entry.phoneticUK, !phonetic.isEmpty {
                        Text("/\(phonetic)/")
                            .font(LFFont.footnote(scale: scale))
                            .foregroundStyle(LFColor.textTertiary)
                    }
                }

                Text(entry.word)
                    .font(LFFont.title2(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)

                if let zh = entry.definitionZH, !zh.isEmpty {
                    Text(zh.replacingOccurrences(of: "\n", with: "；"))
                        .font(LFFont.callout(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                        .lineLimit(2)
                }

                if !topCollocs.isEmpty {
                    HStack(spacing: LFSpacing.xs) {
                        ForEach(Array(topCollocs.enumerated()), id: \.offset) { _, item in
                            Button {
                                appModel.lookupRelatedWord(item.phrase)
                            } label: {
                                Text(item.phrase)
                                    .font(LFFont.footnote(scale: scale, weight: .medium))
                                    .foregroundStyle(LFColor.textPrimary)
                                    .padding(.horizontal, LFSpacing.sm)
                                    .padding(.vertical, 3)
                                    .background(LFColor.fill)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: LFSpacing.sm) {
                    Button("查看详解") {
                        appModel.lookupRelatedWord(entry.word)
                    }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .small))

                    Button("收藏生词") {
                        Task {
                            await appModel.collectCollocation(word: entry.word, phrase: entry.word, translation: entry.definitionZH ?? "")
                        }
                    }
                    .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            WordVisualCardView(
                entry: entry,
                roots: roots,
                emojiGlyph: WordImageProvider.shared.emoji(for: entry.word)
            )
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    private func extractZhToEnCandidates(from res: TranslationResult) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        let primary = res.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !primary.isEmpty, seen.insert(primary.lowercased()).inserted {
            out.append(primary)
        }
        for alt in res.alternatives {
            let body = alt.split(separator: ":", maxSplits: 1).last.map(String.init) ?? alt
            for piece in body.components(separatedBy: CharacterSet(charactersIn: "、,;，")) {
                let w = piece.trimmingCharacters(in: .whitespacesAndNewlines)
                if !w.isEmpty, w.count <= 32, seen.insert(w.lowercased()).inserted {
                    out.append(w)
                }
            }
        }
        return Array(out.prefix(12))
    }

    private func highlightedSuggestionWord(_ word: String, prefix: String, isSelected: Bool) -> AttributedString {
        var attr = AttributedString(word)
        attr.foregroundColor = isSelected ? LFColor.accent : LFColor.textTertiary
        let cleanPrefix = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanPrefix.isEmpty,
           word.lowercased().hasPrefix(cleanPrefix.lowercased()),
           let endIdx = attr.index(attr.startIndex, offsetByCharacters: min(cleanPrefix.count, word.count)) as AttributedString.Index? {
            let range = attr.startIndex..<endIdx
            attr[range].foregroundColor = isSelected ? LFColor.accent : LFColor.textPrimary
            attr[range].inlinePresentationIntent = .stronglyEmphasized
        }
        return attr
    }

    private func applySuggestion(_ item: WordSuggestion) {
        suppressedSuggestText = item.word.trimmed
        lastUserEditedText = nil
        suggestions = []
        selectedSuggestionIndex = nil
        appModel.translateInput = item.word
        appModel.translateCurrent()
    }

    private func runInputHarperSpellCheck() async {
        let raw = appModel.translateInput
        let trimmed = raw.trimmed
        guard trimmed.count >= 2, LanguagePair.detect(for: trimmed) == .enToZh else {
            inputHarperIssues = []
            return
        }
        try? await Task.sleep(nanoseconds: 160_000_000)
        guard !Task.isCancelled, appModel.translateInput == raw else { return }
        let res = await Task.detached(priority: .utility) {
            HarperLocalClient.check(text: raw, language: "en-US")
        }.value
        guard !Task.isCancelled, appModel.translateInput == raw else { return }
        inputHarperIssues = res.issues.filter { !$0.replacements.isEmpty }
    }

    private func handleLiveInputChange() async {
        // 仅在用户在输入框主动增删字符时展示联想选词；从划词浮窗「详细」、关联词或历史记录跳转进来时不弹出
        guard lastUserEditedText == appModel.translateInput else {
            suggestions = []
            selectedSuggestionIndex = nil
            return
        }
        let trimmed = appModel.translateInput.trimmed
        if let suppressed = suppressedSuggestText {
            if trimmed == suppressed {
                return
            }
            // 一旦用户逐字删除或继续编辑，立即解除抑制并重新动态联想
            suppressedSuggestText = nil
        }
        selectedSuggestionIndex = nil
        guard !trimmed.isEmpty else {
            suggestions = []
            return
        }

        // 1. 单词前缀时立刻弹出本地词典联想（毫秒级）
        let isPrefixLike = trimmed.count <= 28 && !trimmed.contains(" ") && !trimmed.contains("\n")
            && trimmed.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || $0 == "-" || $0 == "'") }
        if isPrefixLike, let dict = appModel.dictionaryStore {
            let list = await dict.suggest(prefix: trimmed, limit: 6)
            if !Task.isCancelled {
                suggestions = list
            }
        } else {
            suggestions = []
        }

        // 2. 若未用方向键选择候选词，短防抖后立刻自动反映翻译/查词结果
        try? await Task.sleep(nanoseconds: 260_000_000)
        guard !Task.isCancelled, selectedSuggestionIndex == nil, appModel.translateInput.trimmed == trimmed else {
            return
        }
        appModel.translateCurrent()
    }

    private func loadDailyShowcase() async {
        guard dailyShowcaseEntry == nil, let dict = appModel.dictionaryStore else { return }
        let candidates = ["efficient", "reputation", "resilient", "pragmatic", "architecture", "compass"]
        let dayIndex = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0
        let chosen = candidates[dayIndex % candidates.count]
        let outcome = await dict.lookup(chosen)
        if let entry = outcome.entry {
            dailyShowcaseEntry = entry
        }
    }

    // MARK: - Sentence & Bilingual Result

    @ViewBuilder
    private var sentenceResultArea: some View {
        if (appModel.isTranslating && appModel.translateOutput.isEmpty) || appModel.translateEnrichmentLoading {
            LFDelayedSkeleton(isLoading: true) {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    LFSkeletonBlock(width: 140, height: 22)
                    LFSkeletonBlock(height: 15)
                    LFSkeletonBlock(width: 260, height: 15)
                }
                .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
            }
        }

        if !appModel.translateOutput.isEmpty {
            if isMultiSentence && bilingualSentenceMode {
                bilingualAlignedCard
            } else {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    HStack {
                        Text(appModel.translateEngineID == "google-free" ? "Google 免费翻译" : (appModel.translateEngineID == "apple" ? "Apple 本地离线翻译" : "译文"))
                            .font(LFFont.caption(scale: scale, weight: .semibold))
                            .foregroundStyle(LFColor.accent)
                            .padding(.horizontal, LFSpacing.xs)
                            .padding(.vertical, 2)
                            .background(LFColor.accentSoft)
                            .clipShape(RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous))
                        Spacer()
                    }
                    if appModel.translatePair == .zhToEn {
                        LFInteractiveWordWrap(sentence: appModel.translateOutput, serif: true, fontSize: 15)
                            .environmentObject(appModel)
                    } else {
                        Text(appModel.translateOutput)
                            .font(LFFont.bodyLarge(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                            .lfBodyLargeLineSpacing()
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if !appModel.translateAlternatives.isEmpty {
                        Divider().overlay(LFColor.borderSubtle)
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(appModel.translateAlternatives, id: \.self) { alt in
                                Text(alt)
                                    .font(LFFont.footnote(scale: scale))
                                    .foregroundStyle(LFColor.textSecondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
                .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
            }
        }

        if let lookup = appModel.translateLookup, let system = lookup.systemDefinition, !system.isEmpty {
            let groups = DictionaryDefinitionFormatter.parseSystemDefinition(system)
            VStack(alignment: .leading, spacing: LFSpacing.md) {
                LFSectionHeader(title: "系统词典")
                if groups.isEmpty {
                    Text(system)
                        .font(LFFont.body(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                        .textSelection(.enabled)
                } else {
                    DefinitionListView(groups: groups, maxSensesPerGroup: 6)
                }
            }
            .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
        } else if let lookup = appModel.translateLookup, lookup.entry == nil, !appModel.translateInput.trimmed.isEmpty, appModel.translatePair == .enToZh {
            HStack(spacing: LFSpacing.sm) {
                Image(systemName: "info.circle")
                    .foregroundStyle(LFColor.info)
                Text("本地词库未收录该词，已展示设备端翻译。")
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                Spacer()
            }
            .lfCard(padding: LFSpacing.md, cornerRadius: LFRadius.md, elevation: .e0)
        }

        if !PanelViewModel.isWordLike(appModel.translateInput), !appModel.translateOutput.isEmpty, let analysis = appModel.sentenceAnalysis {
            SentenceAnalysisCard(analysis: analysis) { word in
                appModel.lookupRelatedWord(word)
            }
        }

        if !PanelViewModel.isWordLike(appModel.translateInput), !sentenceCollocations.isEmpty {
            VStack(alignment: .leading, spacing: LFSpacing.sm) {
                LFSectionHeader(title: "句中识别到的地道搭配", count: sentenceCollocations.count)
                ForEach(Array(sentenceCollocations.enumerated()), id: \.offset) { _, item in
                    HStack(spacing: LFSpacing.sm) {
                        Button {
                            appModel.lookupRelatedWord(item.phrase)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.phrase)
                                    .font(LFFont.callout(scale: scale, weight: .medium))
                                    .foregroundStyle(LFColor.textPrimary)
                                if !item.translation.isEmpty {
                                    Text(item.translation)
                                        .font(LFFont.footnote(scale: scale))
                                        .foregroundStyle(LFColor.textSecondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task {
                                await appModel.collectCollocation(
                                    word: item.phrase.split(separator: " ").first.map(String.init) ?? item.phrase,
                                    phrase: item.phrase,
                                    translation: item.translation
                                )
                            }
                        } label: {
                            Label("收藏", systemImage: "star")
                        }
                        .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                    }
                    .padding(.vertical, LFSpacing.xs)
                    if item.phrase != sentenceCollocations.last?.phrase {
                        Divider().overlay(LFColor.borderSubtle)
                    }
                }
            }
            .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e0)
        }

        Color.clear
            .frame(height: 0)
            .task(id: appModel.translateInput) {
                let text = appModel.translateInput.trimmed
                guard !text.isEmpty, !PanelViewModel.isWordLike(text), let dict = appModel.dictionaryStore else {
                    sentenceCollocations = []
                    return
                }
                sentenceCollocations = await dict.matchCollocations(in: text, limit: 6)
            }
    }

    private var bilingualAlignedCard: some View {
        let srcList = splitSentences(appModel.cleanedText?.text ?? appModel.translateInput)
        let dstList = splitSentences(appModel.translateOutput)
        let pairCount = max(srcList.count, dstList.count)

        return VStack(alignment: .leading, spacing: LFSpacing.md) {
            HStack {
                LFOverline(title: "逐句对照", count: pairCount)
                Spacer()
                Text("点击英文单词弹出迷你词卡")
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textTertiary)
            }
            VStack(alignment: .leading, spacing: LFSpacing.md) {
                ForEach(0..<pairCount, id: \.self) { idx in
                    let src = idx < srcList.count ? srcList[idx] : ""
                    let dst = idx < dstList.count ? dstList[idx] : ""
                    let isHovered = hoveredPairIdx == idx
                    HStack(alignment: .top, spacing: LFSpacing.md) {
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(isHovered ? LFColor.accent : LFColor.borderDefault)
                            .frame(width: 2)
                        VStack(alignment: .leading, spacing: 6) {
                            if !src.isEmpty {
                                if appModel.translatePair == .enToZh {
                                    LFInteractiveWordWrap(sentence: src, serif: true, fontSize: 15)
                                        .environmentObject(appModel)
                                } else {
                                    Text(src)
                                        .font(LFFont.body(scale: scale))
                                        .foregroundStyle(LFColor.textPrimary)
                                        .lfBodyLineSpacing()
                                        .textSelection(.enabled)
                                }
                            }
                            if !dst.isEmpty {
                                if appModel.translatePair == .zhToEn {
                                    LFInteractiveWordWrap(sentence: dst, serif: true, fontSize: 15)
                                        .environmentObject(appModel)
                                } else {
                                    Text(dst)
                                        .font(LFFont.body(scale: scale))
                                        .foregroundStyle(LFColor.textSecondary)
                                        .lfBodyLineSpacing()
                                        .textSelection(.enabled)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(LFSpacing.sm)
                    .background(isHovered ? LFColor.accentSoft.opacity(0.6) : .clear)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                    .onHover { hovering in
                        if hovering { hoveredPairIdx = idx }
                        else if hoveredPairIdx == idx { hoveredPairIdx = nil }
                    }
                    .animation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion), value: isHovered)
                }
            }
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    // MARK: - Helpers

    private func languageSegment(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(LFFont.footnote(scale: scale, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? LFColor.accentSoftText : LFColor.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(active ? LFColor.surface : .clear)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.segmentItem, style: .continuous))
                .shadow(color: active ? Color.hex(0x141726, opacity: 0.06) : .clear, radius: 2, y: 1)
        }
        .buttonStyle(.plain)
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
            Image(systemName: "clock")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(LFColor.textSecondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("翻译历史")
        .accessibilityLabel("翻译历史")
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            Task { @MainActor in
                await appModel.importDocument(url)
            }
        }
        return true
    }

    private func clearTranslation() {
        appModel.translateInput = ""
        appModel.translateOutput = ""
        appModel.cleanedText = nil
        appModel.translateError = nil
        appModel.translateLookup = nil
        appModel.translateLookupInfo = nil
        appModel.translateCollected = false
        appModel.translateDocumentName = nil
        appModel.sentenceAnalysis = nil
    }

    private func historyLabel(_ item: TranslationHistoryItem) -> String {
        let preview = item.sourceText.split(whereSeparator: { $0.isNewline }).first.map(String.init) ?? item.sourceText
        let trimmed = preview.count > 36 ? String(preview.prefix(36)) + "…" : preview
        return "\(item.sourceLang) → \(item.targetLang) · \(trimmed)"
    }

    private func splitSentences(_ text: String) -> [String] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        var sentences: [String] = []
        var current = ""
        for ch in normalized {
            current.append(ch)
            if ".!?。！？\n".contains(ch) {
                let t = current.trimmed
                if !t.isEmpty { sentences.append(t) }
                current = ""
            }
        }
        let rem = current.trimmed
        if !rem.isEmpty { sentences.append(rem) }
        return sentences
    }
}
