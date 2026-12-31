import SwiftUI
import AppKit
import LexiFlowCore

/// ⌘K 命令面板：搜索词典单词、生词本、快捷操作与设置分类。
struct CommandPaletteView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var query = ""
    @State private var dictMatches: [WordEntry] = []
    @State private var selectedIndex = 0
    @FocusState private var inputFocused: Bool

    private enum PaletteEntry: Identifiable {
        case word(WordEntry)
        case vocab(VocabItem)
        case action(id: String, title: String, subtitle: String, icon: String, keycap: String?, run: @MainActor () -> Void)
        case setting(SettingsCategory)

        var id: String {
            switch self {
            case .word(let e): return "word:\(e.id)"
            case .vocab(let v): return "vocab:\(v.id)"
            case .action(let id, _, _, _, _, _): return "action:\(id)"
            case .setting(let c): return "setting:\(c.rawValue)"
            }
        }
    }

    private struct SectionGroup: Identifiable {
        let id: String
        let title: String
        let items: [PaletteEntry]
    }

    private var quickActions: [PaletteEntry] {
        [
            .action(id: "startReview", title: "开始今日学习", subtitle: "进入 FSRS 间隔复习", icon: "play.fill", keycap: "⌘4") {
                appModel.section = .learning
                Task { await appModel.beginReview() }
            },
            .action(id: "toggleDoubleClick", title: appModel.prefs.doubleClickLookupEnabled ? "关闭划词/双击取词" : "开启划词/双击取词", subtitle: "划词或双击英文单词弹出翻译浮窗", icon: "hand.tap", keycap: HotKeyFormatter.format(HotKeyRegistry.effective(for: "doubleClick", prefs: appModel.prefs))) {
                appModel.setDoubleClickLookup(enabled: !appModel.prefs.doubleClickLookupEnabled)
            },
            .action(id: "toggleTheme", title: "切换深色 / 浅色外观", subtitle: "当前：\(themeLabel)", icon: "circle.lefthalf.filled", keycap: nil) {
                let next: String = appModel.prefs.appearance == "dark" ? "light" : "dark"
                appModel.updatePrefs { $0.appearance = next }
                appModel.showToast(next == "dark" ? "已切换为深色外观" : "已切换为浅色外观")
            },
            .action(id: "openAI", title: "打开 AI 助手检查器", subtitle: "在右侧并排查看 AI 讲解", icon: "sparkles", keycap: "⌘⌥I") {
                appModel.showAIAssistant.toggle()
            },
            .action(id: "exportCSV", title: "导出生词本 CSV", subtitle: "包含词条、标签、备注与全部语境", icon: "square.and.arrow.up", keycap: nil) {
                Task { await appModel.exportCSV() }
            },
            .action(id: "openSaved", title: "查看收藏句子", subtitle: "管理收藏的翻译与例句", icon: "bookmark", keycap: nil) {
                appModel.section = .savedSentences
            },
            .action(id: "openStats", title: "查看学习统计", subtitle: "趋势、热力图、评分分布与错词", icon: "chart.bar.xaxis", keycap: "⌘5") {
                appModel.section = .statistics
            }
        ]
    }

    private var themeLabel: String {
        switch appModel.prefs.appearance {
        case "light": return "浅色"
        case "dark": return "深色"
        default: return "跟随系统"
        }
    }

    private var groups: [SectionGroup] {
        let q = query.trimmed.lowercased()
        var result: [SectionGroup] = []

        if !q.isEmpty && !dictMatches.isEmpty {
            result.append(SectionGroup(id: "words", title: "词典单词", items: dictMatches.prefix(5).map { .word($0) }))
        }

        if !q.isEmpty {
            let vocabMatches = appModel.vocab.filter {
                $0.word.lowercased().contains(q) || $0.tags.contains(where: { $0.lowercased().contains(q) })
            }.prefix(4)
            if !vocabMatches.isEmpty {
                result.append(SectionGroup(id: "vocab", title: "生词本", items: vocabMatches.map { .vocab($0) }))
            }
        }

        let matchedActions = quickActions.filter { entry in
            guard !q.isEmpty else { return true }
            if case .action(_, let title, let sub, _, _, _) = entry {
                return title.lowercased().contains(q) || sub.lowercased().contains(q)
            }
            return false
        }
        if !matchedActions.isEmpty {
            result.append(SectionGroup(id: "actions", title: "操作", items: matchedActions))
        }

        let matchedSettings = SettingsCategory.allCases.filter { cat in
            guard !q.isEmpty else { return false }
            return cat.title.lowercased().contains(q) || cat.searchKeywords.lowercased().contains(q)
        }
        if !matchedSettings.isEmpty {
            result.append(SectionGroup(id: "settings", title: "设置项", items: matchedSettings.map { .setting($0) }))
        }

        return result
    }

    private var flatItems: [PaletteEntry] {
        groups.flatMap(\.items)
    }

    var body: some View {
        ZStack {
            LFColor.scrim
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(spacing: 0) {
                HStack(spacing: LFSpacing.sm) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(LFColor.accent)
                    TextField("搜索单词、生词、命令或设置…", text: $query)
                        .textFieldStyle(.plain)
                        .font(LFFont.bodyLarge(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                        .focused($inputFocused)
                        .onSubmit { executeSelected() }
                    if !query.isEmpty {
                        LFIconButton(systemImage: "xmark.circle.fill", tooltip: "清除", iconSize: 13) {
                            query = ""
                        }
                    }
                    LFKeycap(text: "Esc")
                }
                .padding(.horizontal, LFSpacing.lg)
                .frame(height: 50)

                Divider().overlay(LFColor.borderSubtle)

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: LFSpacing.sm) {
                            if flatItems.isEmpty {
                                VStack(spacing: LFSpacing.sm) {
                                    Text("未找到匹配项")
                                        .font(LFFont.callout(scale: scale, weight: .medium))
                                        .foregroundStyle(LFColor.textSecondary)
                                    if !query.trimmed.isEmpty {
                                        Button("直接翻译「\(query.trimmed)」") {
                                            let text = query.trimmed
                                            close()
                                            appModel.selectGlobalWord(text)
                                        }
                                        .buttonStyle(LFButtonStyle(variant: .primary, size: .small))
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, LFSpacing.xxl)
                            } else {
                                ForEach(groups) { group in
                                    VStack(alignment: .leading, spacing: LFSpacing.xs) {
                                        LFOverline(title: group.title)
                                            .padding(.horizontal, LFSpacing.md)
                                            .padding(.top, LFSpacing.xs)
                                        ForEach(group.items) { entry in
                                            let flatIdx = flatItems.firstIndex(where: { $0.id == entry.id }) ?? 0
                                            row(for: entry, isSelected: flatIdx == selectedIndex)
                                                .id(entry.id)
                                                .onTapGesture {
                                                    selectedIndex = flatIdx
                                                    execute(entry)
                                                }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(LFSpacing.sm)
                    }
                    .frame(maxHeight: 360)
                    .onChange(of: selectedIndex) { _, newIdx in
                        if flatItems.indices.contains(newIdx) {
                            proxy.scrollTo(flatItems[newIdx].id, anchor: .center)
                        }
                    }
                }

                Divider().overlay(LFColor.borderSubtle)
                HStack(spacing: LFSpacing.lg) {
                    hintItem("↑↓", "选择")
                    hintItem("↩", "执行")
                    hintItem("Esc", "关闭")
                    Spacer()
                }
                .padding(.horizontal, LFSpacing.lg)
                .frame(height: 32)
            }
            .frame(width: 600)
            .background {
                if reduceTransparency {
                    RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous).fill(LFColor.surfaceRaised)
                } else {
                    RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous).fill(.regularMaterial)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous)
                    .stroke(LFColor.borderSubtle, lineWidth: 1)
            )
            .shadow(color: Color.hex(0x141726, opacity: 0.20), radius: 32, y: 12)
            .padding(.bottom, 60)
        }
        .onAppear {
            inputFocused = true
            selectedIndex = 0
        }
        .task(id: query) {
            selectedIndex = 0
            let q = query.trimmed
            guard !q.isEmpty, let store = appModel.dictionaryStore else {
                dictMatches = []
                return
            }
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            dictMatches = await store.search(q, limit: 6)
        }
        .onKeyPress(.upArrow) {
            guard !flatItems.isEmpty else { return .ignored }
            selectedIndex = (selectedIndex - 1 + flatItems.count) % flatItems.count
            return .handled
        }
        .onKeyPress(.downArrow) {
            guard !flatItems.isEmpty else { return .ignored }
            selectedIndex = (selectedIndex + 1) % flatItems.count
            return .handled
        }
        .onKeyPress(.escape) {
            close()
            return .handled
        }
    }

    @ViewBuilder
    private func row(for entry: PaletteEntry, isSelected: Bool) -> some View {
        HStack(spacing: LFSpacing.md) {
            switch entry {
            case .word(let w):
                Image(systemName: "text.book.closed")
                    .font(.system(size: 14))
                    .foregroundStyle(isSelected ? LFColor.accent : LFColor.textSecondary)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(w.word)
                        .font(LFFont.callout(scale: scale, weight: .semibold))
                        .foregroundStyle(LFColor.textPrimary)
                    if let zh = w.definitionZH, !zh.isEmpty {
                        Text(zh.replacingOccurrences(of: "\n", with: " "))
                            .font(LFFont.caption(scale: scale, weight: .regular))
                            .foregroundStyle(LFColor.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                LFKeycap(text: "查词")

            case .vocab(let v):
                Image(systemName: "star.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(LFColor.accent)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(v.word)
                        .font(LFFont.callout(scale: scale, weight: .semibold))
                        .foregroundStyle(LFColor.textPrimary)
                    Text(v.tags.isEmpty ? "生词本 · 查询 \(v.lookupCount) 次" : v.tags.joined(separator: " · "))
                        .font(LFFont.caption(scale: scale, weight: .regular))
                        .foregroundStyle(LFColor.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                LFKeycap(text: "生词本")

            case .action(_, let title, let subtitle, let icon, let keycap, _):
                Image(systemName: icon)
                    .font(.system(size: 14))
                    .foregroundStyle(isSelected ? LFColor.accent : LFColor.textSecondary)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(LFFont.callout(scale: scale, weight: .medium))
                        .foregroundStyle(LFColor.textPrimary)
                    Text(subtitle)
                        .font(LFFont.caption(scale: scale, weight: .regular))
                        .foregroundStyle(LFColor.textTertiary)
                        .lineLimit(1)
                }
                Spacer()
                if let keycap { LFKeycap(text: keycap) }

            case .setting(let cat):
                Image(systemName: cat.systemImage)
                    .font(.system(size: 13))
                    .foregroundStyle(cat.badgeTint)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text("设置 · \(cat.title)")
                        .font(LFFont.callout(scale: scale, weight: .medium))
                        .foregroundStyle(LFColor.textPrimary)
                    Text(cat.searchKeywords)
                        .font(LFFont.caption(scale: scale, weight: .regular))
                        .foregroundStyle(LFColor.textTertiary)
                        .lineLimit(1)
                }
                Spacer()
                LFKeycap(text: "设置")
            }
        }
        .padding(.horizontal, LFSpacing.md)
        .frame(height: 44)
        .background(isSelected ? LFColor.accentSoft : .clear)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
        .contentShape(Rectangle())
    }

    private func hintItem(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            LFKeycap(text: key)
            Text(label)
                .font(LFFont.caption(scale: scale, weight: .regular))
                .foregroundStyle(LFColor.textTertiary)
        }
    }

    private func executeSelected() {
        guard flatItems.indices.contains(selectedIndex) else {
            let q = query.trimmed
            if !q.isEmpty {
                close()
                appModel.selectGlobalWord(q)
            }
            return
        }
        execute(flatItems[selectedIndex])
    }

    private func execute(_ entry: PaletteEntry) {
        let searchSnapshot = query.trimmed
        close()
        switch entry {
        case .word(let w):
            appModel.selectGlobalWord(w.word)
        case .vocab(let v):
            appModel.section = .vocabulary
            appModel.selectVocab(v.id)
        case .action(_, _, _, _, _, let run):
            run()
        case .setting(let cat):
            appModel.openSettings(category: cat, highlight: searchSnapshot.isEmpty ? nil : searchSnapshot)
        }
    }

    private func close() {
        withAnimation(LFMotion.resolve(LFMotion.exit, reduceMotion: reduceMotion)) {
            appModel.showCommandPalette = false
        }
    }
}
