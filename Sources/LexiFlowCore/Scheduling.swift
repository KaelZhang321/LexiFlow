import Foundation

/// FSRS（Free Spaced Repetition Scheduler）排程器：纯函数、可测试。
/// 采用 FSRS-5 默认权重与稳定性/难度公式（19 个权重），保留率默认 90%。
public struct FSRSScheduler: Sendable {
    public static let defaultWeights: [Double] = [
        0.40255, 1.18385, 3.173, 15.69105, 7.1949, 0.5345, 1.4604, 0.0046,
        1.54575, 0.1192, 1.01925, 1.9395, 0.11, 0.29605, 2.2698, 0.2315,
        2.9898, 0.51655, 0.6621
    ]

    private static let factor: Double = 19.0 / 81.0
    private static let decay: Double = -0.5
    private static let learningStepSeconds: TimeInterval = 600   // 10 分钟

    public let weights: [Double]

    public init(weights: [Double] = FSRSScheduler.defaultWeights) {
        self.weights = weights.count >= 19 ? weights : FSRSScheduler.defaultWeights
    }

    // MARK: Retrievability

    public func retrievability(stability: Double, elapsedDays: Double) -> Double {
        guard stability > 0 else { return 0 }
        let t = max(0, elapsedDays)
        return pow(1 + FSRSScheduler.factor * t / stability, FSRSScheduler.decay)
    }

    public func retrievability(card: CardSnapshot, now: Date) -> Double {
        guard let last = card.lastReviewAt, card.stability > 0 else { return 0 }
        return retrievability(stability: card.stability, elapsedDays: max(0, now.timeIntervalSince(last) / 86400))
    }

    // MARK: Initial values

    public func initialStability(rating: ReviewRating) -> Double {
        max(0.1, weights[rating.rawValue - 1])
    }

    public func initialDifficulty(rating: ReviewRating) -> Double {
        clamp(weights[4] - exp(weights[5] * Double(rating.rawValue - 1)) + 1, 1, 10)
    }

    // MARK: Transition formulas

    public func nextDifficulty(_ difficulty: Double, rating: ReviewRating) -> Double {
        let delta = -weights[6] * Double(rating.rawValue - 3)
        let damped = difficulty + delta * (10 - difficulty) / 9
        let reverted = weights[7] * initialDifficulty(rating: .easy) + (1 - weights[7]) * damped
        return clamp(reverted, 1, 10)
    }

    public func nextStabilityAfterRecall(difficulty: Double, stability: Double, retrievability r: Double,
                                         rating: ReviewRating, elapsedDays: Double) -> Double {
        if elapsedDays < 1 {
            // 同日内复习：短期稳定性调整
            let multiplier = exp(weights[17] * (Double(rating.rawValue) - 3 + weights[18]))
            return max(0.1, stability * multiplier)
        }
        let hardPenalty = rating == .hard ? weights[15] : 1.0
        let easyBonus = rating == .easy ? weights[16] : 1.0
        let growth = 1 + exp(weights[8]) * (11 - difficulty) * pow(stability, -weights[9])
            * (exp(weights[10] * (1 - r)) - 1) * hardPenalty * easyBonus
        return max(0.1, stability * max(1, growth))
    }

    public func nextStabilityAfterForget(difficulty: Double, stability: Double, retrievability r: Double) -> Double {
        let s = weights[11] * pow(difficulty, -weights[12])
            * (pow(stability + 1, weights[13]) - 1)
            * exp(weights[14] * (1 - r))
        return clamp(s, 0.1, max(0.1, stability))
    }

    /// 距离约定期限的天数（由稳定性与目标保留率反推）。
    public func intervalDays(stability: Double, desiredRetention: Double) -> Int {
        let retention = clamp(desiredRetention, 0.7, 0.99)
        let days = stability * (pow(retention, 1 / FSRSScheduler.decay) - 1) / FSRSScheduler.factor
        return max(1, Int(days.rounded()))
    }

    // MARK: Public scheduling

    public func schedule(card: CardSnapshot?, rating: ReviewRating, now: Date, config: SchedulerConfig) -> CardSnapshot {
        let old = card ?? CardSnapshot(state: CardState.new.rawValue, dueAt: now)
        let oldState = CardState(rawValue: old.state) ?? .new
        var c = old
        c.reps += 1

        let elapsedDays: Double = old.lastReviewAt.map { max(0, now.timeIntervalSince($0) / 86400) } ?? 0
        c.elapsedDays = Int(elapsedDays)

        switch oldState {
        case .new:
            let s0 = initialStability(rating: rating)
            let d0 = initialDifficulty(rating: rating)
            c.stability = s0
            c.difficulty = d0
            if rating == .again {
                c.state = CardState.learning.rawValue
                c.scheduledDays = 0
                c.dueAt = now.addingTimeInterval(FSRSScheduler.learningStepSeconds)
            } else {
                let days = clampDays(intervalDays(stability: s0, desiredRetention: config.desiredRetention),
                                     maxDays: config.maximumIntervalDays)
                c.state = CardState.review.rawValue
                c.scheduledDays = days
                c.dueAt = now.addingTimeInterval(Double(days) * 86400)
            }
            c.lastReviewAt = now
            return c

        case .learning, .relearning:
            if rating == .again {
                // 留在学习/重学状态，10 分钟后再来
                c.state = oldState.rawValue
                c.scheduledDays = 0
                c.dueAt = now.addingTimeInterval(FSRSScheduler.learningStepSeconds)
                c.lastReviewAt = now
                return c
            }
            let r = retrievability(card: old, now: now)
            let sNew = nextStabilityAfterRecall(difficulty: c.difficulty, stability: max(0.1, c.stability),
                                                retrievability: r, rating: rating, elapsedDays: elapsedDays)
            c.stability = sNew
            c.difficulty = nextDifficulty(c.difficulty, rating: rating)
            let days = clampDays(intervalDays(stability: sNew, desiredRetention: config.desiredRetention),
                                 maxDays: config.maximumIntervalDays)
            c.state = CardState.review.rawValue
            c.scheduledDays = days
            c.dueAt = now.addingTimeInterval(Double(days) * 86400)
            c.lastReviewAt = now
            return c

        case .review:
            let r = retrievability(card: old, now: now)
            let dNew = nextDifficulty(c.difficulty, rating: rating)
            c.difficulty = dNew
            if rating == .again {
                c.stability = nextStabilityAfterForget(difficulty: c.difficulty, stability: max(0.1, c.stability), retrievability: r)
                c.lapses += 1
                c.state = CardState.relearning.rawValue
                c.scheduledDays = 0
                c.dueAt = now.addingTimeInterval(FSRSScheduler.learningStepSeconds)
            } else {
                let sNew = nextStabilityAfterRecall(difficulty: c.difficulty, stability: max(0.1, c.stability),
                                                    retrievability: r, rating: rating, elapsedDays: elapsedDays)
                c.stability = sNew
                let days = clampDays(intervalDays(stability: sNew, desiredRetention: config.desiredRetention),
                                     maxDays: config.maximumIntervalDays)
                c.scheduledDays = days
                c.state = CardState.review.rawValue
                c.dueAt = now.addingTimeInterval(Double(days) * 86400)
            }
            c.lastReviewAt = now
            return c
        }
    }

    /// 四个评分对应的间隔文案（用于评分按钮）。
    public func previewLabels(card: CardSnapshot?, now: Date, config: SchedulerConfig) -> [ReviewRating: String] {
        var labels: [ReviewRating: String] = [:]
        for rating in ReviewRating.allCases {
            let next = schedule(card: card, rating: rating, now: now, config: config)
            if next.state == CardState.learning.rawValue || next.state == CardState.relearning.rawValue {
                labels[rating] = "< 10 分钟"
            } else {
                labels[rating] = Self.formatIntervalDays(next.scheduledDays)
            }
        }
        return labels
    }

    public static func formatIntervalDays(_ days: Int) -> String {
        if days < 1 { return "< 10 分钟" }
        if days >= 30 {
            let months = Double(days) / 30.0
            if months >= 10 {
                return "\(Int(months.rounded())) 月"
            }
            return String(format: "%.1f 月", months)
        }
        return "\(days) 天"
    }

    private func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        min(max(v, lo), hi)
    }

    private func clampDays(_ days: Int, maxDays: Int) -> Int {
        max(1, min(days, max(1, maxDays)))
    }
}

// MARK: - 队列排序（频次加权与 3:1 交错）

public enum PriorityRanker {
    /// 将到期复习卡与新卡按设计排序与交错。input 假定已按到期时间/优先级排好。
    public static func interleave(reviews: [DueCard], newCards: [DueCard], newCardRatio: Int) -> [DueCard] {
        var result: [DueCard] = []
        var r = 0
        var n = 0
        let ratio = max(1, newCardRatio)
        while r < reviews.count || n < newCards.count {
            if n < newCards.count {
                for _ in 0..<ratio where r < reviews.count {
                    result.append(reviews[r])
                    r += 1
                }
                result.append(newCards[n])
                n += 1
            } else {
                while r < reviews.count {
                    result.append(reviews[r])
                    r += 1
                }
            }
        }
        return result
    }

    public static func sortReviews(_ cards: [DueCard]) -> [DueCard] {
        cards.sorted {
            if $0.effectiveDueAt != $1.effectiveDueAt { return $0.effectiveDueAt < $1.effectiveDueAt }
            if $0.dueAt != $1.dueAt { return $0.dueAt < $1.dueAt }
            return $0.vocabID < $1.vocabID
        }
    }

    public static func sortNew(_ cards: [DueCard]) -> [DueCard] {
        cards.sorted {
            if $0.lookupCount != $1.lookupCount { return $0.lookupCount > $1.lookupCount }
            return $0.snapshot.dueAt < $1.snapshot.dueAt
        }
    }
}
