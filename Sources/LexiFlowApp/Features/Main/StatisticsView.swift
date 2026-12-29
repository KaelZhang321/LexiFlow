import SwiftUI
import LexiFlowCore

struct StatisticsView: View {
    @EnvironmentObject var appModel: AppModel

    private var maxDayCount: Int {
        max(1, appModel.dailyPoints.map(\.count).max() ?? 1)
    }

    private var masteredEstimate: String {
        let total = appModel.stats.totalVocab
        if total == 0 { return "0" }
        let low = max(0, Int(Double(total) * 0.15))
        let high = max(1, Int(Double(total) * 0.35))
        return "\(low)–\(high)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionTitle(title: "学习统计", subtitle: "全部数据仅保存在本机，用于回顾自己的学习节奏")

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                    StatCard(title: "累计复习", value: "\(appModel.stats.totalReviews)", systemImage: "checkmark.circle", tint: Theme.accent, caption: "今日 \(appModel.stats.todayReviews) 张")
                    StatCard(title: "连续学习", value: "\(appModel.stats.streakDays) 天", systemImage: "flame", tint: Theme.warning, caption: "逻辑日 04:00 切换")
                    StatCard(title: "保留率估计", value: String(format: "%.0f%%", appModel.stats.retentionEstimate * 100), systemImage: "chart.line.uptrend.xyaxis", tint: Theme.success, caption: "良好及以上评分占比")
                    StatCard(title: "词汇量估算", value: "\(masteredEstimate) / \(appModel.stats.totalVocab)", systemImage: "book.closed", tint: Theme.accent, caption: "按已稳固比例估算，仅供参考")
                }

                chartCard
                breakdownCard
            }
            .padding(24)
            .frame(maxWidth: 1000, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: "近 14 天复习量", subtitle: "柱高为当日复习张数，橙色为“重来”评分次数")
            if appModel.dailyPoints.isEmpty {
                Text("还没有复习记录。完成一组复习后，这里会出现趋势。")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.vertical, 24)
            } else {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(appModel.dailyPoints) { point in
                        VStack(spacing: 6) {
                            Text(point.count > 0 ? "\(point.count)" : "")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Theme.textTertiary)
                                .frame(height: 12)
                            GeometryReader { geometry in
                                VStack(spacing: 0) {
                                    Spacer(minLength: 0)
                                    let totalHeight = geometry.size.height
                                    let againRatio = point.count > 0 ? Double(point.againCount) / Double(point.count) : 0
                                    let barHeight = max(2, totalHeight * CGFloat(point.count) / CGFloat(maxDayCount))
                                    ZStack(alignment: .bottom) {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(Theme.accent.opacity(point.count > 0 ? 0.85 : 0.15))
                                            .frame(height: point.count > 0 ? barHeight : 2)
                                        if point.againCount > 0 {
                                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                .fill(Theme.warning)
                                                .frame(height: max(2, barHeight * CGFloat(againRatio)))
                                        }
                                    }
                                }
                            }
                            .frame(height: 110)
                            Text(dayLabel(point.dayKey))
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private func dayLabel(_ key: String) -> String {
        guard let dash = key.lastIndex(of: "-") else { return key }
        return String(key[key.index(after: dash)...])
    }

    private var breakdownCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "当前学习概况")
            HStack(spacing: 10) {
                overviewItem(title: "学习中", value: "\(appModel.stats.totalVocab)", tint: Theme.accent)
                overviewItem(title: "已归档", value: "\(appModel.stats.archived)", tint: Theme.textSecondary)
                overviewItem(title: "语境总数", value: "\(appModel.stats.contextsCount)", tint: Theme.success)
                overviewItem(title: "今日待复习", value: "\(appModel.stats.dueReview)", tint: Theme.warning)
            }
            Text("统计口径：保留率为良好/掌握评分占总评分比例；词汇量估算依据已稳固比例给出范围，不是精确测试结果。")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private func overviewItem(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Theme.fill.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
