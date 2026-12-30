import SwiftUI
import Combine
import LexiFlowCore

struct MainWindowView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @AppStorage("lexiflow.sidebarCollapsed") private var sidebarCollapsed = false
    @FocusState private var searchFocused: Bool
    @Namespace private var navNamespace

    @State private var hoveredSection: AppSection?
    @State private var showTagsGroup = true
    @State private var suggestionIndex = 0
    @State private var windowWidth: CGFloat = LFSpacing.mainIdealWidth

    private let primarySections: [AppSection] = [.translate, .today, .dictionary, .vocabulary, .learning, .statistics]

    private var isFocusMode: Bool {
        appModel.section == .learning && (appModel.isReviewFocusActive || appModel.isAIQuizFocusActive)
    }

    private var useSheetForAI: Bool {
        windowWidth < 1040
    }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                if !isFocusMode {
                    sidebarView
                        .frame(width: sidebarCollapsed ? 64 : 220)
                        .animation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion), value: sidebarCollapsed)
                    Rectangle()
                        .fill(LFColor.borderSubtle)
                        .frame(width: 1)
                }

                VStack(spacing: 0) {
                    if !isFocusMode {
                        topBar
                        Rectangle().fill(LFColor.borderSubtle).frame(height: 1)
                    }
                    Group {
                        if let error = appModel.bootstrapError {
                            LFEmptyState(
                                systemImage: "exclamationmark.triangle",
                                title: "无法启动 LexiFlow",
                                message: error
                            )
                        } else {
                            contentView
                                .id(appModel.section)
                                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LFColor.bgWindow)
                    .animation(LFMotion.resolve(LFMotion.page, reduceMotion: reduceMotion), value: appModel.section)
                }
            }
            .onAppear { windowWidth = proxy.size.width }
            .onChange(of: proxy.size.width) { oldWidth, newWidth in
                windowWidth = newWidth
                if oldWidth >= 860 && newWidth < 860 && !sidebarCollapsed {
                    sidebarCollapsed = true
                }
            }
        }
        .background(LFColor.bgWindow)
        .inspector(isPresented: Binding(
            get: { appModel.showAIAssistant && !useSheetForAI },
            set: { appModel.showAIAssistant = $0 }
        )) {
            AIAssistantView(ai: appModel.ai, localLLM: appModel.ai.localModelManager, isSheetFallback: false)
                .environmentObject(appModel)
                .inspectorColumnWidth(min: 320, ideal: 360, max: 420)
        }
        .sheet(isPresented: Binding(
            get: { appModel.showAIAssistant && useSheetForAI },
            set: { appModel.showAIAssistant = $0 }
        )) {
            AIAssistantView(ai: appModel.ai, localLLM: appModel.ai.localModelManager, isSheetFallback: true)
                .environmentObject(appModel)
        }
        .overlay {
            if appModel.showCommandPalette {
                CommandPaletteView()
                    .environmentObject(appModel)
                    .transition(.opacity)
                    .zIndex(50)
            }
        }
        .lfToast(appModel.toastItem) {
            appModel.dismissToast()
        }
        .sheet(isPresented: $appModel.showOnboarding) {
            OnboardingView()
                .environmentObject(appModel)
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: $appModel.showSettings) {
            SettingsView(ai: appModel.ai, modelAssets: appModel.modelAssets, localLLM: appModel.ai.localModelManager)
                .environmentObject(appModel)
                .frame(minWidth: 800, idealWidth: 840, minHeight: 600, idealHeight: 640)
        }
        .sheet(isPresented: $appModel.showLessonPlayer) {
            if let entry = appModel.translateEntry ?? appModel.dictionarySelectedEntry {
                WordLessonVideoView(entry: entry)
                    .environmentObject(appModel)
                    .frame(minWidth: 720, minHeight: 520)
            }
        }
        .onAppear {
            Task { await appModel.bootstrap() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .lexiflowFocusGlobalSearch)) { _ in
            searchFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .lexiflowToggleSidebar)) { _ in
            withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                sidebarCollapsed.toggle()
            }
        }
    }

    // MARK: - Left Sidebar

    private var sidebarView: some View {
        let collapsed = sidebarCollapsed
        return VStack(alignment: .leading, spacing: 0) {
            // Brand Header
            HStack(spacing: LFSpacing.sm) {
                Button {
                    appModel.section = .translate
                } label: {
                    HStack(spacing: LFSpacing.sm) {
                        ZStack {
                            RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                                .fill(LFColor.brandGradient)
                                .frame(width: 28, height: 28)
                            Image(systemName: "character.book.closed.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(LFColor.textOnAccent)
                        }
                        if !collapsed {
                            Text("LexiFlow")
                                .font(LFFont.title3(scale: scale))
                                .foregroundStyle(LFColor.textPrimary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("LexiFlow")
                .accessibilityLabel("LexiFlow，返回翻译首页")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, collapsed ? 18 : LFSpacing.lg)
            .frame(height: 52)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: LFSpacing.xs) {
                    // Primary 6 Navigation Items
                    ForEach(primarySections, id: \.self) { section in
                        sidebarNavRow(section, collapsed: collapsed)
                    }

                    Divider()
                        .overlay(LFColor.borderSubtle)
                        .padding(.vertical, LFSpacing.sm)
                        .padding(.horizontal, collapsed ? 6 : 8)

                    // Saved Sentences
                    sidebarNavRow(.savedSentences, collapsed: collapsed)

                    // Tags Quick Filter Group
                    if !collapsed && !appModel.allTags.isEmpty {
                        VStack(alignment: .leading, spacing: LFSpacing.xs) {
                            Button {
                                withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                                    showTagsGroup.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    LFOverline(title: "标签")
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(LFColor.textTertiary)
                                        .rotationEffect(.degrees(showTagsGroup ? 90 : 0))
                                }
                                .padding(.horizontal, LFSpacing.md)
                                .padding(.top, LFSpacing.sm)
                                .padding(.bottom, LFSpacing.xxs)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if showTagsGroup {
                                ForEach(appModel.allTags.prefix(8)) { tagItem in
                                    let isActiveTag = appModel.section == .vocabulary && appModel.vocabSelectedTag == tagItem.tag
                                    Button {
                                        appModel.vocabSelectedTag = isActiveTag ? nil : tagItem.tag
                                        appModel.section = .vocabulary
                                        Task { await appModel.refreshVocab() }
                                    } label: {
                                        HStack(spacing: LFSpacing.sm) {
                                            Image(systemName: "tag")
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(isActiveTag ? LFColor.accent : LFColor.textTertiary)
                                            Text(tagItem.tag)
                                                .font(LFFont.footnote(scale: scale, weight: isActiveTag ? .semibold : .regular))
                                                .foregroundStyle(isActiveTag ? LFColor.accentSoftText : LFColor.textSecondary)
                                                .lineLimit(1)
                                            Spacer()
                                            Text("\(tagItem.count)")
                                                .font(LFFont.caption(scale: scale, weight: .regular).monospacedDigit())
                                                .foregroundStyle(LFColor.textTertiary)
                                        }
                                        .padding(.horizontal, LFSpacing.md)
                                        .frame(height: 28)
                                        .background(isActiveTag ? LFColor.accentSoft : .clear)
                                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, collapsed ? 10 : LFSpacing.sm)
                .padding(.vertical, LFSpacing.sm)
            }

            Spacer(minLength: 0)

            // Bottom Streak & License Mini-Card
            if !collapsed {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        appModel.section = .statistics
                    } label: {
                        HStack(spacing: LFSpacing.sm) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(appModel.stats.streakDays > 0 ? LFColor.warning : LFColor.textDisabled)
                            Text("连续学习 \(appModel.stats.streakDays) 天")
                                .font(LFFont.footnote(scale: scale, weight: .medium))
                                .foregroundStyle(LFColor.textPrimary)
                            Spacer()
                            Text("今日 \(appModel.stats.todayReviews)")
                                .font(LFFont.caption(scale: scale, weight: .regular).monospacedDigit())
                                .foregroundStyle(LFColor.textTertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        appModel.openSettings(category: .license)
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(appModel.trialState.isLicensed ? LFColor.success : (appModel.trialState.canAddContent ? LFColor.accent : LFColor.warning))
                                .frame(width: 6, height: 6)
                            Text(appModel.trialState.badgeText)
                                .font(LFFont.caption(scale: scale, weight: .regular))
                                .foregroundStyle(LFColor.textTertiary)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(LFColor.textDisabled)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(LFSpacing.md)
                .background(LFColor.surface.opacity(0.65))
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                        .stroke(LFColor.borderSubtle, lineWidth: 1)
                )
                .padding(LFSpacing.sm)
            } else {
                VStack(spacing: LFSpacing.sm) {
                    LFIconButton(
                        systemImage: "flame.fill",
                        tooltip: "连续学习 \(appModel.stats.streakDays) 天",
                        tint: appModel.stats.streakDays > 0 ? LFColor.warning : LFColor.textDisabled,
                        iconSize: 15
                    ) {
                        appModel.section = .statistics
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, LFSpacing.md)
            }
        }
        .background {
            if reduceTransparency {
                LFColor.bgSidebar
            } else {
                ZStack {
                    LFColor.bgSidebar.opacity(0.85)
                    Rectangle().fill(.ultraThinMaterial)
                }
            }
        }
    }

    private func sidebarNavRow(_ section: AppSection, collapsed: Bool) -> some View {
        let active = appModel.section == section
        let isHovered = hoveredSection == section
        let dueBadge = section == .learning ? appModel.todayRemainingCount : (section == .savedSentences ? appModel.savedSentences.count : 0)

        return Button {
            selectSection(section)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: active ? section.selectedSystemImage : section.systemImage)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 16, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? LFColor.accentSoftText : LFColor.textSecondary)
                    .frame(width: 20)

                if !collapsed {
                    Text(section.title)
                        .font(LFFont.callout(scale: scale, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? LFColor.accentSoftText : LFColor.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if section == .learning && dueBadge > 0 {
                        Text("\(dueBadge)")
                            .font(LFFont.caption(scale: scale, weight: .semibold).monospacedDigit())
                            .foregroundStyle(LFColor.textOnAccent)
                            .padding(.horizontal, 6)
                            .frame(minWidth: 20, minHeight: 18)
                            .background(LFColor.accent)
                            .clipShape(Capsule())
                    } else if section == .savedSentences && dueBadge > 0 {
                        Text("\(dueBadge)")
                            .font(LFFont.caption(scale: scale, weight: .regular).monospacedDigit())
                            .foregroundStyle(LFColor.textTertiary)
                    }
                }
            }
            .padding(.horizontal, collapsed ? 0 : LFSpacing.md)
            .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
            .frame(height: 34)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                        .fill(LFColor.accentSoft)
                        .matchedGeometryEffect(id: "sidebarSelection", in: navNamespace)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                        .fill(LFColor.fillHover)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering { hoveredSection = section }
            else if hoveredSection == section { hoveredSection = nil }
        }
        .help(shortcutTooltip(for: section))
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func shortcutTooltip(for section: AppSection) -> String {
        switch section {
        case .today: return "今日 ⌘0"
        case .translate: return "翻译 ⌘1"
        case .dictionary: return "词典 ⌘2"
        case .vocabulary: return "生词本 ⌘3"
        case .learning: return "学习 ⌘4"
        case .statistics: return "统计 ⌘5"
        case .savedSentences: return "收藏句子"
        case .settings: return "设置 ⌘,"
        }
    }

    private func selectSection(_ section: AppSection) {
        withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
            appModel.section = section
        }
        switch section {
        case .today, .statistics:
            Task { await appModel.refreshAnalytics() }
        case .learning:
            Task { await appModel.refreshStats() }
        case .vocabulary:
            Task { await appModel.refreshVocab() }
        case .translate:
            Task { await appModel.refreshRecentLookups() }
        case .savedSentences:
            Task { await appModel.refreshSavedSentences() }
        default:
            break
        }
    }

    // MARK: - Unified Top Toolbar (52pt)

    private var topBar: some View {
        HStack(spacing: LFSpacing.md) {
            // Left controls: sidebar toggle + history back/forward
            HStack(spacing: LFSpacing.xs) {
                LFIconButton(
                    systemImage: "sidebar.left",
                    tooltip: sidebarCollapsed ? "展开侧边栏 ⌃⌘S" : "收起侧边栏 ⌃⌘S",
                    iconSize: 15
                ) {
                    withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                        sidebarCollapsed.toggle()
                    }
                }
                LFIconButton(
                    systemImage: "chevron.left",
                    tooltip: "返回上一词 ⌘[",
                    tint: appModel.translateBackStack.isEmpty ? LFColor.textDisabled : LFColor.textSecondary,
                    iconSize: 13
                ) {
                    appModel.goBackInTranslate()
                }
                .disabled(appModel.translateBackStack.isEmpty)

                LFIconButton(
                    systemImage: "chevron.right",
                    tooltip: "前进下一词 ⌘]",
                    tint: appModel.translateForwardStack.isEmpty ? LFColor.textDisabled : LFColor.textSecondary,
                    iconSize: 13
                ) {
                    appModel.goForwardInTranslate()
                }
                .disabled(appModel.translateForwardStack.isEmpty)
            }

            Spacer(minLength: LFSpacing.sm)

            globalSearchField

            Spacer(minLength: LFSpacing.sm)

            // Right controls: AI Inspector + Settings
            HStack(spacing: LFSpacing.xs) {
                Button {
                    withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                        appModel.showAIAssistant.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(appModel.prefs.aiEnabled ? LFColor.ai : LFColor.textTertiary)
                        if windowWidth >= 1120 {
                            Text("AI")
                                .font(LFFont.footnote(scale: scale, weight: .medium))
                                .foregroundStyle(appModel.showAIAssistant ? LFColor.ai : LFColor.textSecondary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(appModel.showAIAssistant ? LFColor.aiSoft : LFColor.surfaceSunken)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                            .stroke(appModel.showAIAssistant ? LFColor.tint(LFColor.ai, .medium) : LFColor.borderSubtle, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help("AI 助手检查器 ⌘⌥I")
                .accessibilityLabel("切换 AI 助手检查器")

                LFIconButton(
                    systemImage: "gearshape",
                    tooltip: "偏好设置 ⌘,",
                    tint: LFColor.textPrimary,
                    size: 30,
                    iconSize: 15
                ) {
                    appModel.openSettings()
                }
            }
        }
        .padding(.horizontal, LFSpacing.lg)
        .frame(height: 52)
        .background(LFColor.surface)
        .zIndex(20)
    }

    // MARK: - Global Search + Dropdown

    private var globalSearchField: some View {
        let targetWidth: CGFloat = searchFocused ? min(520, max(360, windowWidth * 0.42)) : min(440, max(300, windowWidth * 0.34))
        return HStack(spacing: LFSpacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(searchFocused ? LFColor.accent : LFColor.textTertiary)
            TextField("搜索单词或输入要翻译的内容…", text: Binding(
                get: { appModel.globalSearchText },
                set: {
                    suggestionIndex = 0
                    appModel.searchGlobal($0)
                }
            ))
            .textFieldStyle(.plain)
            .font(LFFont.callout(scale: scale))
            .foregroundStyle(LFColor.textPrimary)
            .focused($searchFocused)
            .onSubmit {
                submitHighlightedSuggestion()
            }
            .onKeyPress(.downArrow) {
                let count = appModel.globalSearchResults.prefix(6).count + 1
                if count > 0 { suggestionIndex = (suggestionIndex + 1) % count }
                return .handled
            }
            .onKeyPress(.upArrow) {
                let count = appModel.globalSearchResults.prefix(6).count + 1
                if count > 0 { suggestionIndex = (suggestionIndex - 1 + count) % count }
                return .handled
            }
            .onKeyPress(.escape) {
                searchFocused = false
                return .handled
            }

            if !appModel.globalSearchText.isEmpty {
                Button {
                    appModel.searchGlobal("")
                    searchFocused = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(LFColor.textTertiary)
                }
                .buttonStyle(.plain)
                .help("清空全局搜索")
                .accessibilityLabel("清空全局搜索")
            } else {
                Button {
                    appModel.showCommandPalette = true
                } label: {
                    LFKeycap(text: "⌘K")
                }
                .buttonStyle(.plain)
                .help("打开命令面板 ⌘K")
            }
        }
        .padding(.horizontal, 12)
        .frame(width: targetWidth, height: 32)
        .background(LFColor.surfaceSunken)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                .stroke(searchFocused ? LFColor.accent : LFColor.borderSubtle, lineWidth: searchFocused ? 1.5 : 1)
        )
        .shadow(color: searchFocused ? LFColor.tint(LFColor.accent, .medium) : .clear, radius: 5, y: 0)
        .animation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion), value: searchFocused)
        .overlay(alignment: .topLeading) {
            suggestionsView(width: targetWidth).offset(y: 38)
        }
        .zIndex(30)
        .accessibilityLabel("全局搜索")
    }

    private func submitHighlightedSuggestion() {
        let items = Array(appModel.globalSearchResults.prefix(6))
        if suggestionIndex < items.count {
            appModel.selectGlobalWord(items[suggestionIndex].word)
        } else {
            appModel.submitGlobalSearch()
        }
        searchFocused = false
    }

    @ViewBuilder
    private func suggestionsView(width: CGFloat) -> some View {
        let query = appModel.globalSearchText.trimmed
        if searchFocused && !query.isEmpty {
            let items = Array(appModel.globalSearchResults.prefix(6))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, entry in
                    Button {
                        appModel.selectGlobalWord(entry.word)
                        searchFocused = false
                    } label: {
                        HStack(spacing: LFSpacing.sm) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(entry.word)
                                        .font(LFFont.title3(scale: scale))
                                        .foregroundStyle(LFColor.textPrimary)
                                    if let ph = entry.phoneticUS, !ph.isEmpty {
                                        Text("/\(ph)/")
                                            .font(LFFont.caption(scale: scale, weight: .regular))
                                            .foregroundStyle(LFColor.textTertiary)
                                    }
                                }
                                if let zh = entry.definitionZH, !zh.isEmpty {
                                    Text(zh.replacingOccurrences(of: "\n", with: " "))
                                        .font(LFFont.footnote(scale: scale))
                                        .foregroundStyle(LFColor.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                            LFKeycap(text: "↩")
                        }
                        .padding(.horizontal, LFSpacing.md)
                        .frame(height: LFSpacing.listRowDouble)
                        .background(suggestionIndex == idx ? LFColor.accentSoft : .clear)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(LFColor.borderSubtle)
                }

                Button {
                    appModel.submitGlobalSearch()
                    searchFocused = false
                } label: {
                    HStack(spacing: LFSpacing.sm) {
                        Image(systemName: PanelViewModel.isWordLike(query) ? "text.book.closed" : "character.book.closed")
                            .font(.system(size: 13))
                            .foregroundStyle(LFColor.accent)
                        Text(PanelViewModel.isWordLike(query) ? "查询「\(query)」" : "翻译「\(query)」")
                            .font(LFFont.callout(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        LFKeycap(text: "↵")
                    }
                    .padding(.horizontal, LFSpacing.md)
                    .frame(height: 40)
                    .background(suggestionIndex == items.count ? LFColor.accentSoft : .clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .frame(width: width)
            .modifier(LFElevationModifier(level: .e2, cornerRadius: LFRadius.lg))
        }
    }

    // MARK: - Page Router

    @ViewBuilder
    private var contentView: some View {
        switch appModel.section {
        case .today:
            TodayView()
        case .translate:
            TranslateView()
        case .vocabulary:
            VocabularyView()
        case .learning:
            LearningView(session: appModel.reviewSession, quiz: appModel.aiQuiz)
        case .dictionary:
            DictionaryView()
        case .statistics:
            StatisticsView()
        case .savedSentences:
            SavedSentencesView()
        case .settings:
            SettingsView(ai: appModel.ai, modelAssets: appModel.modelAssets, localLLM: appModel.ai.localModelManager)
        }
    }
}
