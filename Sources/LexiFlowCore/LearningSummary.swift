import Foundation

/// 今日 AI 学习总结的数据快照：把本地统计聚合为稳定文本与指纹，供提示词与本地缓存使用。
public struct LearningSummaryPayload: Sendable, Equatable {
    public let data: String
    public let fingerprint: String

    public init(data: String, fingerprint: String) {
        self.data = data
        self.fingerprint = fingerprint
    }

    public static func build(stats: VocabStats,
                             dailyPoints: [DailyReviewPoint],
                             extendedStats: ExtendedStats,
                             now: Date = Date()) -> LearningSummaryPayload {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd"

        var lines: [String] = []
        lines.append("日期：\(formatter.string(from: now))")
        lines.append("生词总数：\(stats.totalVocab)（已归档 \(stats.archived)）；待复习 \(stats.dueReview)；今日新词待学 \(stats.newAvailable)；今日已复习 \(stats.todayReviews)；累计复习 \(stats.totalReviews)")
        lines.append(String(format: "连续学习：%d 天；FSRS 记忆保留率估计：%.0f%%；已关联语境：%d 条",
                            stats.streakDays, stats.retentionEstimate * 100, stats.contextsCount))

        let states = extendedStats.cardStates
        if states.total > 0 {
            lines.append("卡片状态：新词 \(states.newCount) / 学习中 \(states.learningCount) / 复习中 \(states.reviewCount) / 已掌握 \(states.masteredCount)")
        }

        let ratings = extendedStats.ratingBreakdown
        if ratings.total > 0 {
            lines.append("评分分布：Again \(ratings.again) / Hard \(ratings.hard) / Good \(ratings.good) / Easy \(ratings.easy)")
        }

        let recent = dailyPoints.suffix(7)
        if !recent.isEmpty {
            let trend = recent
                .map { "\($0.dayKey) 复习\($0.count)次(Again \($0.againCount))" }
                .joined(separator: "；")
            lines.append("近 7 天复习：\(trend)")
        }

        let hardest = extendedStats.hardestWords.prefix(5)
            .map { "\($0.word)(Again \($0.againCount)次)" }
            .joined(separator: "、")
        if !hardest.isEmpty {
            lines.append("高频错词 Top：\(hardest)")
        }

        if let source = extendedStats.topSourceApps.first {
            lines.append("主要查词来源：\(source.appName) \(source.count) 次")
        }

        let data = lines.joined(separator: "\n")
        return LearningSummaryPayload(data: data, fingerprint: data)
    }
}
