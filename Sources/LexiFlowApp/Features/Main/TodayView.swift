import SwiftUI
import LexiFlowCore

struct TodayView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredVocabID: String?
    @StateObject private var summaryModel = TodayAISummaryModel()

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

    private var remainingCount: Int {
        appModel.stats.dueReview + appModel.stats.newAvailable
    }

    private var dailyTotalGoal: Int {
        max(1, appModel.stats.todayReviews + remainingCount)
    }

    private var progressFraction: Double {
        if remainingCount == 0 && appModel.stats.todayReviews > 0 { return 1.0 }
        return Double(appModel.stats.todayReviews) / Double(dailyTotalGoal)
    }

    private var estimatedMinutes: Int {
        max(1, Int(ceil(Double(remainingCount) * 18.0 / 60.0)))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LFSpacing.xl) {
                header
                heroTaskCard
                kpiRow
                aiSummaryCard
                heatmapCard
                recentVocabSection
                quickStartBar
            }
            .padding(.horizontal, LFSpacing.xxxl)
            .padding(.vertical, LFSpacing.xxl)
            .frame(maxWidth: LFSpacing.dashboardMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(LFColor.bgWindow)
        .onAppear {
            Task {
                await appModel.refreshAnalytics()
                summaryModel.generateIfNeeded(appModel: appModel)
            }
        }
        .task(id: summaryTriggerKey) {
            guard appModel.isReady else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            summaryModel.generateIfNeeded(appModel: appModel)
        }
    }

    private var summaryTriggerKey: String {
        let recent = appModel.dailyPoints.suffix(7)
            .map { "\($0.dayKey):\($0.count):\($0.againCount)" }
            .joined(separator: ",")
        let hardest = appModel.extendedStats.hardestWords.prefix(5)
            .map { "\($0.word):\($0.againCount)" }
            .joined(separator: ",")
        return [
            appModel.isReady ? "1" : "0",
            "\(appModel.stats.todayReviews)",
            "\(appModel.stats.dueReview)",
            "\(appModel.stats.newAvailable)",
            "\(appModel.stats.totalVocab)",
            "\(appModel.stats.streakDays)",
            String(format: "%.3f", appModel.stats.retentionEstimate),
            recent,
            hardest,
            appModel.prefs.aiProvider
        ].joined(separator: "|")
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: LFSpacing.md) {
            greetingTitle
                .font(LFFont.title1(scale: scale))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: LFSpacing.md)
            if !appModel.isReady {
                ProgressView().controlSize(.small)
            }
            Text(dateText)
                .font(LFFont.footnote(scale: scale))
                .foregroundStyle(LFColor.textTertiary)
                .fixedSize()
        }
    }

    private var greetingTitle: Text {
        if remainingCount > 0 {
            return Text("\(greeting)，今天还有 ")
                .foregroundStyle(LFColor.textPrimary)
            + Text("\(remainingCount)")
                .font(LFFont.title1(scale: scale).monospacedDigit())
                .foregroundStyle(LFColor.accent)
            + Text(" 个单词待学习")
                .foregroundStyle(LFColor.textPrimary)
        } else if appModel.stats.todayReviews > 0 {
            return Text("\(greeting)，")
                .foregroundStyle(LFColor.textPrimary)
            + Text("今日学习任务已完成")
                .foregroundStyle(LFColor.success)
        } else {
            return Text("\(greeting)，开始今天的语言探索")
                .foregroundStyle(LFColor.textPrimary)
        }
    }

    // MARK: - Hero Task Card (Full Width, Balanced & Responsive)

    private var heroTaskCard: some View {
        let isDone = remainingCount == 0 && appModel.stats.todayReviews > 0
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: LFSpacing.xl) {
                heroProgressSummary(isDone: isDone)
                Spacer(minLength: LFSpacing.md)
                heroActionButtons
            }
            VStack(alignment: .leading, spacing: LFSpacing.lg) {
                heroProgressSummary(isDone: isDone)
                heroActionButtons
            }
        }
        .padding(LFSpacing.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack(alignment: .topLeading) {
                LFColor.surface
                RadialGradient(
                    colors: [LFColor.tint(LFColor.accent, .subtle), .clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: 360
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous)
                .stroke(LFColor.borderSubtle, lineWidth: 1)
        )
    }

    private func heroProgressSummary(isDone: Bool) -> some View {
        HStack(alignment: .center, spacing: LFSpacing.xl) {
            LFProgressRing(
                progress: progressFraction,
                size: 72,
                lineWidth: 8,
                tint: LFColor.accent,
                label: "\(appModel.stats.todayReviews)/\(dailyTotalGoal)",
                isComplete: isDone
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: LFSpacing.sm) {
                    Text(isDone ? "今日任务已完成" : "今日学习任务")
                        .font(LFFont.title2(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                    if remainingCount > 0 {
                        LFBadge(style: .custom(text: "\(appModel.stats.dueReview) 复习", color: LFColor.accent))
                        LFBadge(style: .custom(text: "+ \(appModel.stats.newAvailable) 新词", color: LFColor.info))
                    }
                }

                if remainingCount > 0 {
                    Text("预计用时约 \(estimatedMinutes) 分钟 · 按 FSRS 排程与查词频次排序")
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                } else if appModel.stats.totalVocab == 0 {
                    Text("还没有收藏的词。去翻译中心或按 ⌥D 划词，收藏你的第一个生词。")
                        .font(LFFont.callout(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                        .lfBodyLineSpacing()
                } else {
                    Text("今天已完成 \(appModel.stats.todayReviews) 张卡片，去学习页试试 AI 强化测验巩固记忆吧。")
                        .font(LFFont.callout(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
            }
        }
    }

    private var heroActionButtons: some View {
        HStack(spacing: LFSpacing.sm) {
            if remainingCount > 0 {
                Button {
                    appModel.section = .learning
                    Task { await appModel.beginReview() }
                } label: {
                    HStack(spacing: LFSpacing.sm) {
                        Image(systemName: "play.fill")
                        Text(appModel.stats.todayReviews > 0 ? "继续今日学习" : "开始今日学习")
                        LFKeycap(text: "⌘4", onAccent: true)
                    }
                }
                .buttonStyle(LFButtonStyle(variant: .primary, size: .large))
                .disabled(!appModel.isReady)
            } else {
                Button {
                    appModel.section = .translate
                } label: {
                    Label("打开翻译中心", systemImage: "character.book.closed")
                }
                .buttonStyle(LFButtonStyle(variant: .primary, size: .large))
            }

            Button {
                appModel.section = remainingCount > 0 ? .translate : .learning
            } label: {
                Text(remainingCount > 0 ? "去翻译查词" : "AI 强化测验")
            }
            .buttonStyle(LFButtonStyle(variant: .secondary, size: .large))
        }
        .fixedSize()
    }

    // MARK: - 4 Equal-Height KPI Cards

    private var kpiRow: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 190), spacing: LFSpacing.md)],
            spacing: LFSpacing.md
        ) {
            StatCard(
                title: "连续学习",
                value: "\(appModel.stats.streakDays) 天",
                systemImage: "flame.fill",
                tint: appModel.stats.streakDays > 0 ? LFColor.warning : LFColor.textTertiary,
                caption: appModel.stats.streakDays > 0 ? "保持每日复习节奏" : "今天完成 1 词即点亮"
            )
            StatCard(
                title: "记忆保留",
                value: String(format: "%.0f%%", appModel.stats.retentionEstimate * 100),
                systemImage: "chart.line.uptrend.xyaxis",
                tint: LFColor.success,
                caption: "FSRS 综合稳定度估计"
            )
            StatCard(
                title: "生词总数",
                value: "\(appModel.stats.totalVocab)",
                systemImage: "star.fill",
                tint: LFColor.accent,
                caption: "已关联语境 \(appModel.stats.contextsCount) 条"
            )
            StatCard(
                title: "今日已复",
                value: "\(appModel.stats.todayReviews)",
                systemImage: "checkmark.circle.fill",
                tint: LFColor.info,
                caption: "待复习 \(appModel.stats.dueReview) · 新词 \(appModel.stats.newAvailable)"
            )
        }
    }

    // MARK: - AI Learning Summary Card

    private var aiSummaryCard: some View {
        let provider = appModel.ai.providerKind(from: appModel.prefs)
        return VStack(alignment: .leading, spacing: LFSpacing.md) {
            HStack(spacing: LFSpacing.sm) {
                Image(systemName: "sparkles")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(LFColor.ai)
                Text("AI 学习总结")
                    .font(LFFont.title3(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                let badgeText = provider == .embedded ? "离线 0.6B" : (provider == .ollama ? "本地" : "BYOK")
                LFBadge(style: .custom(text: badgeText, color: LFColor.ai))
                Spacer(minLength: LFSpacing.sm)
                if summaryModel.isGenerating {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(summaryModel.summary.isEmpty ? "正在分析学习数据…" : "生成中…")
                            .font(LFFont.caption(scale: scale, weight: .regular))
                            .foregroundStyle(LFColor.textSecondary)
                    }
                } else {
                    Button {
                        summaryModel.regenerate(appModel: appModel)
                    } label: {
                        Label(summaryModel.summary.isEmpty ? "生成总结" : "重新生成", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                    .disabled(!appModel.isReady)
                }
            }

            if summaryModel.isGenerating && summaryModel.summary.isEmpty {
                VStack(alignment: .leading, spacing: LFSpacing.sm) {
                    LFSkeletonBlock(width: 280, height: 13)
                    LFSkeletonBlock(height: 13)
                    LFSkeletonBlock(width: 210, height: 13)
                }
                .padding(.vertical, LFSpacing.sm)
            } else if let error = summaryModel.error, summaryModel.summary.isEmpty {
                LFInlineError(message: error, isWarning: true, actionTitle: "前往设置") {
                    appModel.openSettings(category: .ai)
                }
            } else if summaryModel.summary.isEmpty {
                Text(summaryEmptyHint(provider: provider))
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                    .lfBodyLineSpacing()
            } else {
                Text(summaryModel.summary)
                    .font(LFFont.body(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                    .lfBodyLineSpacing()
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .opacity(summaryModel.isGenerating ? 0.65 : 1)

                HStack(spacing: 6) {
                    if summaryModel.usedCache {
                        MetaChip(text: "本地缓存", tint: LFColor.textTertiary)
                    }
                    if let updated = summaryModel.lastUpdated {
                        Text("更新于 \(updated.formatted(date: .omitted, time: .shortened)) · 基于本地学习统计 · AI 生成仅供参考")
                            .font(LFFont.caption(scale: scale, weight: .regular))
                            .foregroundStyle(LFColor.textTertiary)
                    }
                }
            }
        }
        .padding(LFSpacing.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack(alignment: .topTrailing) {
                LFColor.surface
                RadialGradient(
                    colors: [LFColor.tint(LFColor.ai, .subtle), .clear],
                    center: .topTrailing,
                    startRadius: 10,
                    endRadius: 300
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous)
                .stroke(LFColor.tint(LFColor.ai, .strong), lineWidth: 1)
        )
    }

    private func summaryEmptyHint(provider: AIProviderKind) -> String {
        if provider.isOnDeviceOffline {
            return "正在根据你的连续学习、复习进度与错词数据生成总结…"
        }
        return "点击右上角「生成总结」，将把当前学习统计概要发送至 \(provider.title) 并给出学习情况分析与后续改善建议。"
    }

    // MARK: - Heatmap Card (20 Weeks)

    private var heatmapCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSectionHeader(title: "学习热力图") {
                Button("查看详细统计 ›") {
                    appModel.section = .statistics
                }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LFHeatmap(points: appModel.heatmapPoints, weeks: 20, cellSize: 12)
            }
        }
        .lfCard(padding: LFSpacing.xl, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    // MARK: - Recent Vocabulary Grid

    private var recentVocabSection: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSectionHeader(title: "最近收藏", count: min(appModel.vocab.count, 8)) {
                if !appModel.vocab.isEmpty {
                    Button("查看全部 ›") {
                        appModel.section = .vocabulary
                    }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                }
            }

            if appModel.vocab.isEmpty {
                HStack(spacing: LFSpacing.sm) {
                    Image(systemName: "star")
                        .foregroundStyle(LFColor.accent)
                    Text("收藏的词会出现在这里，自动按原形归并并附带原句语境。")
                        .font(LFFont.callout(scale: scale))
                        .foregroundStyle(LFColor.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e0)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 200), spacing: LFSpacing.md)],
                    spacing: LFSpacing.md
                ) {
                    ForEach(Array(appModel.vocab.prefix(8))) { item in
                        let isHovered = hoveredVocabID == item.id
                        let meta = appModel.vocabCardMeta[item.id]
                        Button {
                            appModel.section = .vocabulary
                            appModel.selectVocab(item.id)
                        } label: {
                            HStack(spacing: LFSpacing.sm) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(item.word)
                                            .font(LFFont.title3(scale: scale))
                                            .foregroundStyle(LFColor.textPrimary)
                                            .lineLimit(1)
                                        if let meta {
                                            Circle()
                                                .fill(LFColor.cardStateColor(state: meta.state, stability: meta.stability, isArchived: item.isArchived))
                                                .frame(width: 6, height: 6)
                                        }
                                    }
                                    Text(item.phonetic.map { "/\($0)/" } ?? (item.tags.isEmpty ? "加入于 \(item.createdAt.formatted(date: .abbreviated, time: .omitted))" : item.tags.prefix(2).joined(separator: " · ")))
                                        .font(LFFont.footnote(scale: scale))
                                        .foregroundStyle(LFColor.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                if item.lookupCount > 1 {
                                    MetaChip(text: "\(item.lookupCount)×", tint: LFColor.accent, softBackground: LFColor.accentSoft)
                                }
                            }
                            .padding(.horizontal, LFSpacing.lg)
                            .frame(height: 58)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(isHovered ? LFColor.fillHover : LFColor.surface)
                            .clipShape(RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous)
                                    .stroke(LFColor.borderSubtle, lineWidth: 1)
                            )
                            .offset(y: isHovered && !reduceMotion ? -1 : 0)
                            .animation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion), value: isHovered)
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            if hovering { hoveredVocabID = item.id }
                            else if hoveredVocabID == item.id { hoveredVocabID = nil }
                        }
                        .help("打开生词「\(item.word)」")
                    }
                }
            }
        }
    }

    // MARK: - Quick Start Bar

    private var quickStartBar: some View {
        HStack(spacing: LFSpacing.md) {
            LFOverline(title: "快速开始", systemImage: "bolt.fill", tint: LFColor.accent)
                .fixedSize()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: LFSpacing.sm) {
                    quickChip(HotKeyFormatter.format(HotKeyRegistry.effective(for: "selection", prefs: appModel.prefs)), "划词翻译") {
                        appModel.openSettings(category: .capture)
                    }
                    quickChip(HotKeyFormatter.format(HotKeyRegistry.effective(for: "screenshot", prefs: appModel.prefs)), "截图 OCR") {
                        appModel.openSettings(category: .shortcuts)
                    }
                    quickChip(HotKeyFormatter.format(HotKeyRegistry.effective(for: "clipboard", prefs: appModel.prefs)), "剪贴板翻译") {
                        appModel.pasteIntoSentenceInput()
                        appModel.section = .translate
                        appModel.translateCurrent()
                    }
                    quickChip(HotKeyFormatter.format(HotKeyRegistry.effective(for: "miniReview", prefs: appModel.prefs)), "迷你复习") {
                        appModel.section = .learning
                        Task { await appModel.beginReview() }
                    }
                    quickChip("⌘K", "命令面板") {
                        appModel.showCommandPalette = true
                    }
                }
            }
            HStack(spacing: 6) {
                Circle()
                    .fill(appModel.settingsAccessibilityTrusted ? LFColor.success : LFColor.warning)
                    .frame(width: 6, height: 6)
                Text(appModel.settingsAccessibilityTrusted ? "辅助功能已授权" : "辅助功能未授权")
                    .font(LFFont.caption(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.textSecondary)
            }
            .fixedSize()
            .onTapGesture { appModel.openSettings(category: .capture) }
            .help("点击管理划词与辅助功能权限")
        }
        .lfCard(padding: LFSpacing.lg, cornerRadius: LFRadius.lg, elevation: .e0)
    }

    private func quickChip(_ key: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                LFKeycap(text: key)
                Text(label)
                    .font(LFFont.footnote(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.textSecondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(LFColor.fill)
            .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
