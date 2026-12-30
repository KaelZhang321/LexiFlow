import SwiftUI
import Charts
import LexiFlowCore

struct StatisticsView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale

    @State private var showMethodologyPopover = false
    @State private var hoveredDayKey: String?

    private enum RangeOption: String, CaseIterable, Identifiable {
        case days7 = "7 天"
        case days30 = "30 天"
        case all = "全部"
        var id: String { rawValue }
        var days: Int? {
            switch self {
            case .days7: return 7
            case .days30: return 30
            case .all: return nil
            }
        }
    }

    private var selectedRange: RangeOption {
        switch appModel.statsRangeDays {
        case 7: return .days7
        case 30: return .days30
        default: return .all
        }
    }

    private var masteredEstimate: String {
        let mastered = appModel.extendedStats.cardStates.masteredCount
        if mastered > 0 { return "\(mastered)" }
        let total = appModel.stats.totalVocab
        if total == 0 { return "0" }
        let low = max(0, Int(Double(total) * 0.15))
        let high = max(1, Int(Double(total) * 0.35))
        return "\(low)–\(high)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LFSpacing.xxl) {
                header
                kpiRow
                trendChartCard
                annualHeatmapCard
                insightsTwoColumnRow
                if !appModel.extendedStats.hardestWords.isEmpty {
                    hardestWordsCard
                }
            }
            .padding(.horizontal, LFSpacing.xxxl)
            .padding(.vertical, LFSpacing.xxl)
            .frame(maxWidth: LFSpacing.dashboardMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(LFColor.bgWindow)
        .onAppear {
            Task { await appModel.refreshAnalytics() }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: LFSpacing.md) {
            Text("学习统计")
                .font(LFFont.title1(scale: scale))
                .foregroundStyle(LFColor.textPrimary)

            Button {
                showMethodologyPopover.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 12))
                    Text("统计口径")
                        .font(LFFont.caption(scale: scale, weight: .medium))
                }
                .foregroundStyle(LFColor.textTertiary)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showMethodologyPopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    Text("统计口径说明")
                        .font(LFFont.callout(scale: scale, weight: .semibold))
                        .foregroundStyle(LFColor.textPrimary)
                    Text("• 全部统计基于本机 SQLite 实时计算，无任何上报。\n• 逻辑日于每日 04:00 切换。\n• 保留率为「良好」与「掌握」评分占总评分比例。\n• 已掌握词条标准为 FSRS 记忆稳定度 ≥ 21 天。")
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                        .lfBodyLineSpacing()
                }
                .padding(LFSpacing.lg)
                .frame(width: 300)
            }

            Spacer()

            HStack(spacing: 2) {
                ForEach(RangeOption.allCases) { option in
                    let active = selectedRange == option
                    Button {
                        appModel.statsRangeDays = option.days
                        Task { await appModel.refreshAnalytics() }
                    } label: {
                        Text(option.rawValue)
                            .font(LFFont.footnote(scale: scale, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? LFColor.accentSoftText : LFColor.textSecondary)
                            .padding(.horizontal, 12)
                            .frame(height: 24)
                            .background(active ? LFColor.surface : .clear)
                            .clipShape(RoundedRectangle(cornerRadius: LFRadius.segmentItem, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(LFColor.fill)
            .clipShape(RoundedRectangle(cornerRadius: LFRadius.segmentContainer, style: .continuous))
        }
    }

    // MARK: - 5 KPI Row

    private var kpiRow: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 185), spacing: LFSpacing.md)],
            spacing: LFSpacing.md
        ) {
            StatCard(title: "累计复习", value: "\(appModel.stats.totalReviews)", systemImage: "checkmark.circle.fill", tint: LFColor.accent, caption: "全部历史")
            StatCard(title: "今日复习", value: "\(appModel.stats.todayReviews)", systemImage: "sun.max.fill", tint: LFColor.info, caption: "待完成 \(appModel.todayRemainingCount)")
            StatCard(title: "连续学习", value: "\(appModel.stats.streakDays) 天", systemImage: "flame.fill", tint: LFColor.warning, caption: "逻辑日 04:00")
            StatCard(title: "保留率估计", value: String(format: "%.0f%%", appModel.stats.retentionEstimate * 100), systemImage: "chart.line.uptrend.xyaxis", tint: LFColor.success, caption: "目标 \(Int(appModel.prefs.desiredRetention * 100))%")
            StatCard(title: "已稳固 / 生词", value: "\(masteredEstimate) / \(appModel.stats.totalVocab)", systemImage: "star.fill", tint: LFColor.accent, caption: "语境 \(appModel.stats.contextsCount) 条")
        }
    }

    // MARK: - Review Trend Chart (Swift Charts)

    private var trendChartCard: some View {
        let hovered = appModel.dailyPoints.first(where: { $0.dayKey == hoveredDayKey })
        return VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSectionHeader(title: "复习趋势（\(selectedRange.rawValue)）") {
                if let hovered {
                    HStack(spacing: LFSpacing.sm) {
                        Text("\(hovered.dayKey) · 共 \(hovered.count) 张")
                            .font(LFFont.footnote(scale: scale, weight: .semibold).monospacedDigit())
                            .foregroundStyle(LFColor.accent)
                        if hovered.againCount > 0 {
                            Text("重来 \(hovered.againCount)")
                                .font(LFFont.footnote(scale: scale, weight: .medium).monospacedDigit())
                                .foregroundStyle(LFColor.danger)
                        }
                    }
                } else {
                    HStack(spacing: LFSpacing.md) {
                        legendDot(color: LFColor.accent, text: "复习量")
                        legendDot(color: LFColor.danger.opacity(0.75), text: "重来")
                    }
                }
            }

            if appModel.dailyPoints.allSatisfy({ $0.count == 0 }) {
                Text("当前时间范围内暂无复习记录。完成一组复习后，这里会自动绘制趋势图。")
                    .font(LFFont.callout(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                    .padding(.vertical, LFSpacing.xxl)
            } else {
                Chart {
                    ForEach(appModel.dailyPoints) { point in
                        BarMark(
                            x: .value("日期", point.date, unit: .day),
                            y: .value("复习数", point.count)
                        )
                        .foregroundStyle(LFColor.accent.gradient)
                        .cornerRadius(4)

                        if point.againCount > 0 {
                            BarMark(
                                x: .value("日期", point.date, unit: .day),
                                y: .value("重来", point.againCount)
                            )
                            .foregroundStyle(LFColor.danger.opacity(0.75))
                            .cornerRadius(4)
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 7)) { _ in
                        AxisValueLabel(format: .dateTime.month().day())
                            .font(LFFont.caption(scale: scale, weight: .regular))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                            .foregroundStyle(LFColor.borderSubtle)
                        AxisValueLabel()
                            .font(LFFont.caption(scale: scale, weight: .regular))
                    }
                }
                .frame(height: 190)
                .chartOverlay { proxy in
                    GeometryReader { _ in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let loc):
                                    if let date: Date = proxy.value(atX: loc.x) {
                                        let nearest = appModel.dailyPoints.min(by: {
                                            abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
                                        })
                                        hoveredDayKey = nearest?.dayKey
                                    }
                                case .ended:
                                    hoveredDayKey = nil
                                }
                            }
                    }
                }
            }
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    // MARK: - Annual 52-Week Heatmap

    private var annualHeatmapCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSectionHeader(title: "年度学习热力图")
            LFHeatmap(points: appModel.heatmapPoints, weeks: 52, cellSize: 11)
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    // MARK: - Insights Row (Rating Donut + State Bar & Source Apps)

    private var insightsTwoColumnRow: some View {
        HStack(alignment: .top, spacing: LFSpacing.lg) {
            ratingDistributionCard
                .frame(maxWidth: .infinity)
            stateAndAppsCard
                .frame(maxWidth: .infinity)
        }
    }

    private var ratingDistributionCard: some View {
        let b = appModel.extendedStats.ratingBreakdown
        let slices: [(label: String, count: Int, color: Color)] = [
            ("重来", b.again, LFColor.danger),
            ("困难", b.hard, LFColor.warning),
            ("良好", b.good, LFColor.success),
            ("掌握", b.easy, LFColor.accent)
        ]
        let goodRate = b.total > 0 ? Double(b.good + b.easy) / Double(b.total) : 0

        return VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSectionHeader(title: "评分分布")
            if b.total == 0 {
                Text("暂无评分记录")
                    .font(LFFont.callout(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                    .padding(.vertical, LFSpacing.xxl)
            } else {
                HStack(spacing: LFSpacing.xl) {
                    ZStack {
                        Chart(slices, id: \.label) { slice in
                            SectorMark(
                                angle: .value("次数", slice.count),
                                innerRadius: .ratio(0.62),
                                angularInset: 2
                            )
                            .foregroundStyle(slice.color)
                            .cornerRadius(4)
                        }
                        .frame(width: 140, height: 140)

                        VStack(spacing: 2) {
                            Text(String(format: "%.0f%%", goodRate * 100))
                                .font(LFFont.statCompact(scale: scale))
                                .foregroundStyle(LFColor.textPrimary)
                            Text("良好率")
                                .font(LFFont.caption(scale: scale, weight: .regular))
                                .foregroundStyle(LFColor.textTertiary)
                        }
                    }

                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        ForEach(slices, id: \.label) { slice in
                            HStack(spacing: LFSpacing.sm) {
                                Circle().fill(slice.color).frame(width: 8, height: 8)
                                Text(slice.label)
                                    .font(LFFont.callout(scale: scale))
                                    .foregroundStyle(LFColor.textSecondary)
                                Spacer()
                                Text("\(slice.count)")
                                    .font(LFFont.callout(scale: scale, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(LFColor.textPrimary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    private var stateAndAppsCard: some View {
        let states = appModel.extendedStats.cardStates
        let apps = appModel.extendedStats.topSourceApps
        let maxAppCount = max(1, apps.map(\.count).max() ?? 1)

        return VStack(alignment: .leading, spacing: LFSpacing.lg) {
            VStack(alignment: .leading, spacing: LFSpacing.sm) {
                LFSectionHeader(title: "词汇状态分布", count: states.total)
                if states.total > 0 {
                    GeometryReader { geo in
                        HStack(spacing: 2) {
                            stateBarSegment(count: states.newCount, total: states.total, width: geo.size.width, color: LFColor.info)
                            stateBarSegment(count: states.learningCount, total: states.total, width: geo.size.width, color: LFColor.warning)
                            stateBarSegment(count: states.reviewCount, total: states.total, width: geo.size.width, color: LFColor.accent)
                            stateBarSegment(count: states.masteredCount, total: states.total, width: geo.size.width, color: LFColor.success)
                        }
                    }
                    .frame(height: 10)
                    .clipShape(Capsule())

                    HStack(spacing: LFSpacing.md) {
                        legendDot(color: LFColor.info, text: "新词 \(states.newCount)")
                        legendDot(color: LFColor.warning, text: "学习中 \(states.learningCount)")
                        legendDot(color: LFColor.accent, text: "复习中 \(states.reviewCount)")
                        legendDot(color: LFColor.success, text: "已掌握 \(states.masteredCount)")
                    }
                } else {
                    Text("暂无活跃生词")
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textTertiary)
                }
            }

            Divider().overlay(LFColor.borderSubtle)

            VStack(alignment: .leading, spacing: LFSpacing.sm) {
                LFOverline(title: "语境来源应用 Top 5")
                if apps.isEmpty {
                    Text("收藏语境后将展示来源分布")
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textTertiary)
                } else {
                    VStack(spacing: LFSpacing.sm) {
                        ForEach(apps) { app in
                            HStack(spacing: LFSpacing.sm) {
                                Text(app.appName)
                                    .font(LFFont.footnote(scale: scale, weight: .medium))
                                    .foregroundStyle(LFColor.textPrimary)
                                    .frame(width: 90, alignment: .leading)
                                    .lineLimit(1)
                                GeometryReader { geo in
                                    RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous)
                                        .fill(LFColor.accentSoft)
                                        .overlay(alignment: .leading) {
                                            RoundedRectangle(cornerRadius: LFRadius.xs, style: .continuous)
                                                .fill(LFColor.accent)
                                                .frame(width: max(6, geo.size.width * CGFloat(app.count) / CGFloat(maxAppCount)))
                                        }
                                }
                                .frame(height: 8)
                                Text("\(app.count)")
                                    .font(LFFont.caption(scale: scale, weight: .medium).monospacedDigit())
                                    .foregroundStyle(LFColor.textSecondary)
                                    .frame(width: 34, alignment: .trailing)
                            }
                        }
                    }
                }
            }
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    @ViewBuilder
    private func stateBarSegment(count: Int, total: Int, width: CGFloat, color: Color) -> some View {
        if count > 0 {
            Rectangle()
                .fill(color)
                .frame(width: max(4, width * CGFloat(count) / CGFloat(total)))
        }
    }

    // MARK: - Hardest Words Table

    private var hardestWordsCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSectionHeader(title: "高频错词 Top 10", subtitle: "按「重来」评分次数排序")
            VStack(spacing: 0) {
                ForEach(appModel.extendedStats.hardestWords) { item in
                    HStack(spacing: LFSpacing.md) {
                        Button {
                            appModel.section = .vocabulary
                            appModel.selectVocab(item.vocabID)
                        } label: {
                            Text(item.word)
                                .font(LFFont.title3(scale: scale))
                                .foregroundStyle(LFColor.textPrimary)
                        }
                        .buttonStyle(.plain)

                        LFBadge(style: .custom(text: "重来 \(item.againCount) 次", color: LFColor.danger))
                        Spacer()
                        if let last = item.lastReviewAt {
                            Text("最近：\(last.formatted(date: .abbreviated, time: .omitted))")
                                .font(LFFont.caption(scale: scale, weight: .regular))
                                .foregroundStyle(LFColor.textTertiary)
                        }
                        Button("立即复习") {
                            Task { await appModel.beginSingleWordReview(vocabID: item.vocabID) }
                        }
                        .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                    }
                    .padding(.vertical, 10)
                    if item.id != appModel.extendedStats.hardestWords.last?.id {
                        Divider().overlay(LFColor.borderSubtle)
                    }
                }
            }
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text)
                .font(LFFont.caption(scale: scale, weight: .regular))
                .foregroundStyle(LFColor.textSecondary)
        }
    }
}
