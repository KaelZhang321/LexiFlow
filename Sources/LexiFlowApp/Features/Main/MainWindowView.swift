import SwiftUI
import Combine
import LexiFlowCore

struct MainWindowView: View {
    @EnvironmentObject var appModel: AppModel
    @FocusState private var searchFocused: Bool
    private let primarySections: [AppSection] = [.translate, .dictionary, .vocabulary, .learning]

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Rectangle().fill(Theme.separator).frame(height: 1)
            Group {
                if let error = appModel.bootstrapError {
                    EmptyStateView(
                        systemImage: "exclamationmark.triangle",
                        title: "无法启动 LexiFlow",
                        message: error
                    )
                } else {
                    contentView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.windowBackground)
        }
        .background(Theme.windowBackground)
        .toastOverlay(appModel.toast)
        .sheet(isPresented: $appModel.showOnboarding) {
            OnboardingView()
                .environmentObject(appModel)
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: $appModel.showSettings) {
            SettingsView()
                .environmentObject(appModel)
                .frame(minWidth: 760, idealWidth: 820, minHeight: 620, idealHeight: 680)
        }
        .sheet(isPresented: $appModel.showAIAssistant) {
            AIAssistantView()
                .environmentObject(appModel)
        }
        .sheet(isPresented: $appModel.showLessonPlayer) {
            if let entry = appModel.translateEntry {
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
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            brandButton
            userMenu
            Spacer(minLength: 8)
            globalSearchField
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                ForEach(primarySections, id: \.self) { section in
                    navButton(section)
                }
            }
            .padding(3)
            .background(Theme.fill)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            settingsButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(.bar)
    }

    private var brandButton: some View {
        Button {
            appModel.section = .translate
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Theme.brandGradient)
                        .frame(width: 26, height: 26)
                    Image(systemName: "character.book.closed.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text("LexiFlow")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("LexiFlow，返回翻译首页")
    }

    private var userMenu: some View {
        Menu {
            Button { appModel.section = .today } label: { Label("今日概览", systemImage: "sun.max") }
            Button { appModel.section = .statistics } label: { Label("学习统计", systemImage: "chart.bar.xaxis") }
            Divider()
            Button {
                appModel.refreshTrialState()
                appModel.showSettings = true
            } label: {
                Label("用户与许可证（\(appModel.trialState.badgeText)）", systemImage: "person.text.rectangle")
            }
            Button { appModel.showOnboarding = true } label: { Label("重新查看引导", systemImage: "questionmark.circle") }
        } label: {
            HStack(spacing: 5) {
                ZStack {
                    Circle().fill(Theme.accentSoft).frame(width: 26, height: 26)
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.accent)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("用户菜单，当前\(appModel.trialState.badgeText)")
    }

    private var globalSearchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textTertiary)
            TextField("搜索单词或输入要翻译的内容", text: Binding(
                get: { appModel.globalSearchText },
                set: { appModel.searchGlobal($0) }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .focused($searchFocused)
            .onSubmit {
                appModel.submitGlobalSearch()
                searchFocused = false
            }
            if !appModel.globalSearchText.isEmpty {
                Button {
                    appModel.searchGlobal("")
                    searchFocused = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空全局搜索")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(minWidth: 220, idealWidth: 360, maxWidth: 420)
        .background(Theme.fill)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .topLeading) {
            suggestionsView.offset(y: 40)
        }
        .zIndex(10)
        .accessibilityLabel("全局搜索")
    }

    @ViewBuilder
    private var suggestionsView: some View {
        let query = appModel.globalSearchText.trimmed
        if searchFocused && !query.isEmpty && (!appModel.globalSearchResults.isEmpty || !PanelViewModel.isWordLike(query)) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(appModel.globalSearchResults.prefix(6)) { entry in
                    Button {
                        appModel.selectGlobalWord(entry.word)
                        searchFocused = false
                    } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.word)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                if let zh = entry.definitionZH, !zh.isEmpty {
                                    Text(zh.replacingOccurrences(of: "\n", with: " "))
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.turn.down.left")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Theme.separator)
                }
                Button {
                    appModel.submitGlobalSearch()
                    searchFocused = false
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: PanelViewModel.isWordLike(query) ? "text.book.closed" : "character.book.closed")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.accent)
                        Text(PanelViewModel.isWordLike(query) ? "查询“\(query)”" : "翻译“\(query)”")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text("↵")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .frame(width: 380)
            .background(Theme.content)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        }
    }

    private func shortTitle(_ section: AppSection) -> String {
        switch section {
        case .translate: return "翻译"
        case .dictionary: return "词典"
        case .vocabulary: return "生词本"
        case .learning: return "学习"
        default: return section.title
        }
    }

    private func navButton(_ section: AppSection) -> some View {
        let active = appModel.section == section
        return Button {
            appModel.section = section
            switch section {
            case .learning:
                Task { await appModel.refreshStats() }
            case .vocabulary:
                Task { await appModel.refreshVocab() }
            case .translate:
                Task { await appModel.refreshRecentLookups() }
            default:
                break
            }
        } label: {
            Text(shortTitle(section))
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(active ? Theme.accent : Theme.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? Theme.content : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .shadow(color: active ? .black.opacity(0.06) : .clear, radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(shortTitle(section))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var settingsButton: some View {
        Button {
            appModel.refreshTrialState()
            appModel.showSettings = true
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 30, height: 30)
                .background(Theme.fill)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("设置")
    }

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
            LearningView()
        case .dictionary:
            DictionaryView()
        case .statistics:
            StatisticsView()
        case .settings:
            SettingsView()
        }
    }
}
