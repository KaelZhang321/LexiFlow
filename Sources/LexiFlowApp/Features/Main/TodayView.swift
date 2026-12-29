import SwiftUI
import LexiFlowCore

struct TodayView: View {
    @EnvironmentObject var appModel: AppModel

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "早上好"
        case 12..<18: return "下午好"
        default: return "晚上好"
        }
    }

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEEE"
        return formatter.string(from: Date())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                statsGrid
                HStack(alignment: .top, spacing: 16) {
                    todayTasks
                    recentVocab
                }
                shortcutHint
            }
            .padding(24)
            .frame(maxWidth: 1080, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greeting)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(dateText)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            if !appModel.isReady {
                ProgressView().controlSize(.small)
            }
        }
    }

    private var statsGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
            StatCard(
                title: "今日待复习",
                value: "\(appModel.stats.dueReview)",
                systemImage: "clock.arrow.circlepath",
                tint: Theme.accent,
                caption: "上限 \(appModel.prefs.dailyReviewLimit) 张 / 天"
            )
            StatCard(
                title: "可学新词",
                value: "\(appModel.stats.newAvailable)",
                systemImage: "sparkles",
                tint: Theme.success,
                caption: "新词上限 \(appModel.prefs.dailyNewLimit) / 天"
            )
            StatCard(
                title: "生词总数",
                value: "\(appModel.stats.totalVocab)",
                systemImage: "book.closed",
                tint: Theme.warning,
                caption: "语境 \(appModel.stats.contextsCount) 条"
            )
            StatCard(
                title: "连续学习",
                value: "\(appModel.stats.streakDays) 天",
                systemImage: "flame",
                tint: appModel.stats.streakDays > 0 ? Theme.danger : Theme.textSecondary,
                caption: "今日已复习 \(appModel.stats.todayReviews) 张"
            )
        }
    }

    private var todayTasks: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "今日任务", subtitle: appModel.stats.dueReview + appModel.stats.newAvailable > 0 ? "按 FSRS 排程 + 查词频次优先级排列" : "今天已完成或暂无到期卡片")
            if appModel.stats.dueReview + appModel.stats.newAvailable == 0 {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Theme.success)
                    Text(appModel.stats.totalVocab == 0 ? "还没有收藏的词。按 ⌥D 划词并收藏，开始积累第一条词汇。" : "今天的复习完成了，去读点什么吧。")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            } else {
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(appModel.stats.dueReview) 复习")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("+ \(appModel.stats.newAvailable) 新词")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                }
            }
            HStack(spacing: 8) {
                Button {
                    appModel.section = .learning
                    Task { await appModel.beginReview() }
                } label: {
                    Label("开始复习", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!appModel.isReady)

                Button("打开翻译中心") {
                    appModel.section = .translate
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private var recentVocab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: "最近收藏", subtitle: "最近加入生词本的 \(min(appModel.vocab.count, 6)) 个词")
                Spacer()
                if !appModel.vocab.isEmpty {
                    Button("查看全部") {
                        appModel.section = .vocabulary
                    }
                    .buttonStyle(GhostButtonStyle())
                }
            }
            if appModel.vocab.isEmpty {
                Text("收藏的词会出现在这里，并自动按原形归并。")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(appModel.vocab.prefix(6))) { item in
                        Button {
                            appModel.section = .vocabulary
                            appModel.selectVocab(item.id)
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.word)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                    if !item.tags.isEmpty {
                                        Text(item.tags.prefix(3).joined(separator: " · ").uppercased())
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(Theme.textTertiary)
                                    }
                                }
                                Spacer()
                                if item.lookupCount > 1 {
                                    Text("查到 \(item.lookupCount) 次")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Theme.accent)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if item.id != appModel.vocab.prefix(6).last?.id {
                            Divider().overlay(Theme.separator)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private var shortcutHint: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "keyboard")
                    .foregroundStyle(Theme.accent)
                Text("快捷入口")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(appModel.settingsAccessibilityTrusted ? "辅助功能已授权" : "辅助功能未授权（可手动粘贴兜底）")
                    .font(.system(size: 11.5))
                    .foregroundStyle(appModel.settingsAccessibilityTrusted ? Theme.success : Theme.textSecondary)
            }
            HStack(spacing: 18) {
                shortcutItem("⌥D", "划词翻译")
                shortcutItem("⌥V", "剪贴板翻译")
                shortcutItem("⌥L", "迷你复习")
                shortcutItem("⌘⇧F", "主窗口搜索（词典）")
            }
        }
        .cardBackground(padding: 14)
    }

    private func shortcutItem(_ key: String, _ label: String) -> some View {
        HStack(spacing: 6) {
            Text(key)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Theme.fill)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
        }
    }
}
