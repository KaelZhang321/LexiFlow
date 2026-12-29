import SwiftUI
import LexiFlowCore

struct MainWindowView: View {
    @EnvironmentObject var appModel: AppModel

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Rectangle()
                .fill(Theme.separator)
                .frame(height: 1)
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
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 10) {
            userMenu
            if appModel.section != .translate {
                Button {
                    appModel.section = .translate
                } label: {
                    Label("返回翻译", systemImage: "chevron.left")
                        .font(.system(size: 12.5, weight: .medium))
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(GhostButtonStyle())
                .accessibilityLabel("返回翻译首页")
            }
            Spacer(minLength: 8)
            if appModel.section != .translate {
                Text(appModel.section.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 8)
            }
            topBarButton("学习", systemImage: "graduationcap", active: appModel.section == .learning) {
                appModel.section = (appModel.section == .learning) ? .translate : .learning
                if appModel.section == .learning {
                    Task { await appModel.refreshStats() }
                }
            }
            topBarButton("设置", systemImage: "gearshape", active: appModel.showSettings) {
                appModel.refreshTrialState()
                appModel.showSettings = true
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var userMenu: some View {
        Menu {
            Section("我的") {
                Button {
                    appModel.section = .today
                } label: {
                    Label("今日概览", systemImage: "sun.max")
                }
                Button {
                    appModel.section = .vocabulary
                } label: {
                    Label("生词本", systemImage: "book")
                }
                Button {
                    appModel.section = .dictionary
                } label: {
                    Label("词典中心", systemImage: "text.book.closed")
                }
                Button {
                    appModel.section = .statistics
                } label: {
                    Label("学习统计", systemImage: "chart.bar.xaxis")
                }
            }
            Divider()
            Button {
                appModel.refreshTrialState()
                appModel.showSettings = true
            } label: {
                Label("用户与许可证（\(appModel.trialState.badgeText)）", systemImage: "person.text.rectangle")
            }
            Button {
                appModel.showOnboarding = true
            } label: {
                Label("重新查看引导", systemImage: "questionmark.circle")
            }
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(Theme.accentSoft)
                        .frame(width: 28, height: 28)
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.accent)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("用户")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(appModel.trialState.badgeText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Theme.fill)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("用户菜单，当前\(appModel.trialState.badgeText)")
    }

    private func topBarButton(_ title: String, systemImage: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 12.5, weight: .medium))
                Text(title)
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(active ? Theme.accent : Theme.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(active ? Theme.accentSoft : Theme.fill)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    // MARK: - Content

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
