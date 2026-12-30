import SwiftUI
import AppKit
import UniformTypeIdentifiers
import LexiFlowCore

struct TranslateView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var dragStartRatio: CGFloat?
    @State private var liveSplitRatio: CGFloat?
    @State private var showDocumentImporter = false
    @State private var isDropTargeted = false
    @State private var swapRotation: Double = 0
    @State private var bilingualSentenceMode = true
    @State private var hoveredPairIdx: Int?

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

    private var isMultiSentence: Bool {
        let src = (appModel.cleanedText?.text ?? appModel.translateInput).trimmed
        guard !src.isEmpty, !PanelViewModel.isWordLike(src) else { return false }
        return splitSentences(src).count >= 2 && splitSentences(appModel.translateOutput).count >= 2
    }

    var body: some View {
        GeometryReader { proxy in
            let isHorizontal = proxy.size.width >= 820
            VStack(alignment: .leading, spacing: LFSpacing.md) {
                if let error = appModel.translateError {
                    LFInlineError(message: error, actionTitle: "重试") {
                        appModel.translateCurrent()
                    }
                }

                if isHorizontal {
                    horizontalWorkspace(totalWidth: proxy.size.width - LFSpacing.xxl * 2)
                } else {
                    verticalWorkspace(totalHeight: proxy.size.height - LFSpacing.xxl * 2)
                }
            }
            .padding(LFSpacing.xxl)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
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

    // MARK: - Responsive Layouts

    private func horizontalWorkspace(totalWidth: CGFloat) -> some View {
        let handleWidth: CGFloat = 14
        let minLeft: CGFloat = 320
        let maxLeft: CGFloat = min(540, max(minLeft, totalWidth - 420 - handleWidth))
        let persisted = CGFloat(min(max(appModel.prefs.translateSourceRatio, 0.30), 0.52))
        let ratio = liveSplitRatio ?? persisted
        let leftWidth = min(max(totalWidth * ratio, minLeft), maxLeft)

        return HStack(spacing: 0) {
            sourceColumn
                .frame(width: leftWidth)
            verticalSplitHandle(totalWidth: totalWidth, currentRatio: ratio)
            targetColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func verticalWorkspace(totalHeight: CGFloat) -> some View {
        let topHeight = max(140, min(260, totalHeight * 0.30))
        return VStack(spacing: LFSpacing.md) {
            sourceColumn
                .frame(height: topHeight)
            targetColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Left / Source Column

    private var sourceColumn: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            // Language Segmented Control + Swap
            HStack(spacing: LFSpacing.sm) {
                HStack(spacing: 3) {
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
                .padding(3)
                .background(LFColor.fill)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.segmentContainer, style: .continuous))

                LFIconButton(systemImage: "arrow.left.arrow.right", tooltip: "交换语言与译文", iconSize: 13) {
                    withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                        swapRotation += 180
                    }
                    appModel.swapTranslatePair()
                }
                .rotationEffect(.degrees(swapRotation))

                Spacer(minLength: 0)

                if let doc = appModel.translateDocumentName {
                    MetaChip(text: doc, tint: LFColor.accent, softBackground: LFColor.accentSoft)
                }
            }

            // Source Editor Card (with Drag & Drop)
            VStack(alignment: .leading, spacing: LFSpacing.sm) {
                ZStack(alignment: .topLeading) {
                    if appModel.translateInput.isEmpty {
                        Text("输入单词、短语或句子，按 ↩ 翻译")
                            .font(LFFont.bodyLarge(scale: scale))
                            .foregroundStyle(LFColor.textDisabled)
                            .padding(.top, 9)
                            .padding(.leading, 8)
                            .allowsHitTesting(false)
                    }
                    SourceTextEditor(text: $appModel.translateInput) {
                        appModel.translateCurrent()
                    }
                    .accessibilityLabel("原文输入框")

                    if isDropTargeted {
                        VStack(spacing: LFSpacing.sm) {
                            Image(systemName: "doc.badge.plus")
                                .font(.system(size: 24, weight: .medium))
                                .foregroundStyle(LFColor.accent)
                            Text("松开以导入文档（PDF / TXT / MD / DOCX）")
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

                if let cleaned = appModel.cleanedText, cleaned.wasCleaned {
                    HStack(spacing: 6) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 11))
                            .foregroundStyle(LFColor.info)
                        Text("已清洗：\(cleaned.summary)")
                            .font(LFFont.footnote(scale: scale))
                            .foregroundStyle(LFColor.info)
                            .lineLimit(1)
                        Spacer()
                        Button("撤销") {
                            appModel.undoTextCleaning()
                        }
                        .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                    }
                }

                Divider().overlay(LFColor.borderSubtle)

                // Source Bottom Bar
                HStack(spacing: LFSpacing.xs) {
                    Text("\(appModel.translateInput.count) 字符")
                        .font(LFFont.caption(scale: scale, weight: .regular).monospacedDigit())
                        .foregroundStyle(appModel.translateInput.count > 10000 ? LFColor.warning : LFColor.textTertiary)

                    Image(systemName: "lock.shield")
                        .font(.system(size: 11))
                        .foregroundStyle(LFColor.textTertiary)
                        .help("文本仅在本机处理；词典、例句、发音与设备端翻译均离线运行，不收集任何内容。")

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

            // Quick Lookups when input is empty
            if appModel.translateInput.trimmed.isEmpty && !appModel.recentLookups.isEmpty {
                recentLookupsStrip
            }
        }
    }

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

    private var recentLookupsStrip: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            LFOverline(title: "最近查词", count: appModel.recentLookups.count)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 120, maximum: .infinity), spacing: LFSpacing.sm, alignment: .leading)],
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
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                        .background(LFColor.surface)
                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                                .stroke(LFColor.borderSubtle, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .help(word)
                }
            }
        }
    }

    // MARK: - Right / Target Column

    private var targetColumn: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            // Target Action Bar
            HStack(spacing: LFSpacing.sm) {
                Text(appModel.translateEntry != nil ? "单词详解" : "译文")
                    .font(LFFont.callout(scale: scale, weight: .semibold))
                    .foregroundStyle(LFColor.textSecondary)

                if isMultiSentence && appModel.translateEntry == nil {
                    HStack(spacing: 2) {
                        languageSegment(title: "逐句", active: bilingualSentenceMode) { bilingualSentenceMode = true }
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

            // Scrollable Result Body
            ScrollView {
                VStack(alignment: .leading, spacing: LFSpacing.lg) {
                    if appModel.translateInput.trimmed.isEmpty && appModel.translateOutput.isEmpty && appModel.translateLookup == nil && !appModel.isTranslating {
                        idleTargetState
                    } else if let entry = appModel.translateEntry {
                        WordStudyPanel(entry: entry)
                        if !appModel.translateOutput.isEmpty {
                            DisclosureGroup("查看设备端机器翻译") {
                                Text(appModel.translateOutput)
                                    .font(LFFont.body(scale: scale))
                                    .foregroundStyle(LFColor.textSecondary)
                                    .lfBodyLineSpacing()
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, LFSpacing.sm)
                            }
                            .font(LFFont.footnote(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.textSecondary)
                            .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e0)
                        }
                    } else {
                        sentenceResultArea
                    }
                }
                .padding(.bottom, LFSpacing.lg)
            }
        }
    }

    // MARK: - Idle State & Sentence Result

    private var idleTargetState: some View {
        VStack(alignment: .leading, spacing: LFSpacing.xl) {
            if !appModel.translationHistory.isEmpty {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    LFSectionHeader(title: "最近翻译")
                    VStack(spacing: LFSpacing.sm) {
                        ForEach(appModel.translationHistory.prefix(5)) { item in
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
            } else {
                LFEmptyState(
                    systemImage: "character.book.closed",
                    title: "开始翻译或查词",
                    message: "输入英文单词查看释义、例句、词根词缀与近反义词；输入句子或拖入文档查看逐句对照与点词速查。"
                )
            }
        }
    }

    @ViewBuilder
    private var sentenceResultArea: some View {
        // Loading Skeleton (delayed 250ms)
        if (appModel.isTranslating && appModel.translateOutput.isEmpty) || appModel.translateEnrichmentLoading {
            LFDelayedSkeleton(isLoading: true) {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    LFSkeletonBlock(width: 140, height: 24)
                    LFSkeletonBlock(height: 16)
                    LFSkeletonBlock(height: 16)
                    LFSkeletonBlock(width: 240, height: 16)
                }
                .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
            }
        }

        if !appModel.translateOutput.isEmpty {
            if isMultiSentence && bilingualSentenceMode {
                bilingualAlignedCard
            } else {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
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
                }
                .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
            }
        }

        // System Dictionary Fallback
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

        // Sentence Analysis Card
        if !PanelViewModel.isWordLike(appModel.translateInput), !appModel.translateOutput.isEmpty, let analysis = appModel.sentenceAnalysis {
            SentenceAnalysisCard(analysis: analysis) { word in
                appModel.lookupRelatedWord(word)
            }
        }
    }

    private var bilingualAlignedCard: some View {
        let srcList = splitSentences(appModel.cleanedText?.text ?? appModel.translateInput)
        let dstList = splitSentences(appModel.translateOutput)
        let pairCount = max(srcList.count, dstList.count)

        return VStack(alignment: .leading, spacing: LFSpacing.lg) {
            HStack {
                LFOverline(title: "逐句对照", count: pairCount)
                Spacer()
                Text("点击英文单词可弹出迷你词卡")
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textTertiary)
            }
            VStack(alignment: .leading, spacing: LFSpacing.lg) {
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

    // MARK: - Split Handle & Utilities

    private func verticalSplitHandle(totalWidth: CGFloat, currentRatio: CGFloat) -> some View {
        ZStack {
            Color.clear
            Capsule()
                .fill(LFColor.borderDefault)
                .frame(width: 4, height: 36)
        }
        .frame(width: 14)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    let base = dragStartRatio ?? currentRatio
                    if dragStartRatio == nil { dragStartRatio = base }
                    let delta = totalWidth > 0 ? value.translation.width / totalWidth : 0
                    liveSplitRatio = min(max(base + delta, 0.30), 0.52)
                }
                .onEnded { _ in
                    let final = liveSplitRatio ?? currentRatio
                    liveSplitRatio = nil
                    dragStartRatio = nil
                    appModel.updatePrefs { $0.translateSourceRatio = Double(min(max(final, 0.30), 0.52)) }
                }
        )
        .onTapGesture(count: 2) {
            liveSplitRatio = nil
            appModel.updatePrefs { $0.translateSourceRatio = 0.40 }
            appModel.showToast("已重置分栏比例")
        }
        .help("拖动调整左右分栏，双击重置")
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
