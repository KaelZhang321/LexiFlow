import SwiftUI
import AppKit
import LexiFlowCore

private struct FloatingContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct FloatingCardView: View {
    @EnvironmentObject var vm: PanelViewModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var manualFocused: Bool

    private var scrollAreaHeight: CGFloat {
        let h = vm.measuredContentHeight > 0 ? vm.measuredContentHeight : 80
        return min(max(h, 48), 420)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                content
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(key: FloatingContentHeightKey.self, value: geo.size.height)
                        }
                    )
            }
            .frame(height: scrollAreaHeight)
            .onPreferenceChange(FloatingContentHeightKey.self) { height in
                let rounded = ceil(height)
                if rounded > 0, abs(vm.measuredContentHeight - rounded) > 1 {
                    vm.measuredContentHeight = rounded
                }
            }

            LFColor.borderSubtle.frame(height: 1)
            bottomActionBar
        }
        .frame(minWidth: 280, maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous)
                .fill(LFColor.surfaceRaised)
        )
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LFRadius.xl, style: .continuous)
                .stroke(LFColor.borderDefault, lineWidth: 1)
        )
        .onExitCommand {
            NotificationCenter.default.post(name: .lexiflowClosePanel, object: nil)
        }
        .onChange(of: vm.manualFocusToken) { _, _ in
            if vm.isManual { manualFocused = true }
        }
        .onAppear {
            if vm.isManual { manualFocused = true }
        }
    }

    // MARK: - Fixed Header (36pt)

    private var header: some View {
        HStack(spacing: LFSpacing.sm) {
            Image(systemName: "character.book.closed.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(LFColor.accent)
            Text(vm.sourceLabel.map { $0.isEmpty ? "LexiFlow" : $0 } ?? "LexiFlow")
                .font(LFFont.footnote(scale: scale, weight: .medium))
                .foregroundStyle(vm.isPinned ? LFColor.accentSoftText : LFColor.textSecondary)
                .lineLimit(1)

            if vm.isPinned {
                Text("已固定")
                    .font(LFFont.caption(scale: scale, weight: .semibold))
                    .foregroundStyle(LFColor.accent)
            }

            Spacer(minLength: 4)

            LFIconButton(
                systemImage: vm.isPinned ? "pin.fill" : "pin",
                tooltip: vm.isPinned ? "取消固定 ⌘P" : "固定浮窗 ⌘P",
                tint: LFColor.textSecondary,
                active: vm.isPinned,
                size: 26,
                iconSize: 11
            ) {
                vm.isPinned.toggle()
            }
            .keyboardShortcut("p", modifiers: .command)

            LFIconButton(
                systemImage: "arrow.counterclockwise",
                tooltip: "复位浮窗位置",
                size: 26,
                iconSize: 11
            ) {
                NotificationCenter.default.post(name: .lexiflowResetPanelPosition, object: nil)
            }

            if !vm.query.trimmed.isEmpty {
                LFIconButton(
                    systemImage: "arrow.up.left.and.arrow.down.right",
                    tooltip: "在主窗口展开详情 ⌘↩",
                    size: 26,
                    iconSize: 11
                ) {
                    vm.openInMainWindow()
                }
            }

            LFIconButton(
                systemImage: "xmark",
                tooltip: "关闭浮窗 Esc",
                size: 26,
                iconSize: 11
            ) {
                NotificationCenter.default.post(name: .lexiflowClosePanel, object: nil)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 36)
        .background(vm.isPinned ? LFColor.accentSoft : .clear)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if vm.isManual {
            manualView
        } else if vm.isRevisionMode {
            revisionSection
        } else if vm.isLoading && !vm.canShowWordSection && vm.translation == nil {
            loadingSkeleton
        } else {
            VStack(alignment: .leading, spacing: LFSpacing.md) {
                if vm.canShowWordSection {
                    wordSection
                }
                if vm.isAddingContext {
                    contextEditorCard
                }
                if vm.isSentenceMode {
                    if vm.canShowWordSection { Divider().overlay(LFColor.borderSubtle) }
                    sentenceSection
                }
                if let error = vm.errorMessage {
                    if error.contains("安全输入") || error.contains("密码管理器") {
                        blockedPrivacyView(message: error)
                    } else {
                        LFInlineError(message: error, isWarning: true, actionTitle: "手动输入") {
                            vm.showManual(initialText: vm.query)
                        }
                    }
                }
                if !vm.isManual && !vm.isLoading && !vm.canShowWordSection && vm.translation == nil && vm.errorMessage == nil {
                    LFInlineError(message: "未找到结果", isWarning: true, actionTitle: "手动输入") {
                        vm.showManual(initialText: vm.query)
                    }
                }
            }
        }
    }

    private var loadingSkeleton: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFSkeletonBlock(width: 120, height: 22)
            LFSkeletonBlock(width: 280, height: 14)
            LFSkeletonBlock(width: 210, height: 14)
        }
        .padding(.vertical, LFSpacing.sm)
    }

    private func blockedPrivacyView(message: String) -> some View {
        VStack(spacing: LFSpacing.sm) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 26))
                .foregroundStyle(LFColor.warning)
            Text(message)
                .font(LFFont.callout(scale: scale))
                .foregroundStyle(LFColor.textSecondary)
                .multilineTextAlignment(.center)
            Button("手动输入") {
                vm.showManual(initialText: "")
            }
            .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, LFSpacing.md)
    }

    private var manualView: some View {
        VStack(alignment: .leading, spacing: LFSpacing.md) {
            LFOverline(title: "手动查询")
            TextField("粘贴或输入单词或句子…", text: $vm.query, axis: .vertical)
                .textFieldStyle(.plain)
                .font(LFFont.body(scale: scale))
                .lineLimit(1...4)
                .padding(10)
                .background(LFColor.surfaceSunken)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                        .stroke(LFColor.borderDefault, lineWidth: 1)
                )
                .focused($manualFocused)
                .onSubmit { vm.submitManual() }
            HStack(spacing: LFSpacing.sm) {
                Button("翻译") { vm.submitManual() }
                    .buttonStyle(LFButtonStyle(variant: .primary, size: .small))
                Button("粘贴剪贴板") {
                    if let string = NSPasteboard.general.string(forType: .string) {
                        vm.query = string
                    }
                }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                Spacer()
            }
            if let error = vm.errorMessage {
                LFInlineError(message: error, isWarning: true)
            }
        }
    }

    // MARK: - Word Section

    private var wordSection: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            // 第一行：单词 + 收藏星标（存词同时存语境）+ 置顶/关闭
            HStack(alignment: .center, spacing: LFSpacing.xs) {
                Text(vm.displayWord)
                    .font(LFFont.wordCompact(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .textSelection(.enabled)
                Spacer(minLength: 4)
                Button {
                    if !vm.isCollected {
                        vm.collectCurrent()
                    }
                } label: {
                    Image(systemName: vm.isCollected ? "star.fill" : "star")
                        .font(LFFont.callout(scale: scale, weight: .medium))
                        .foregroundStyle(vm.isCollected ? LFColor.warning : LFColor.textSecondary)
                }
                .buttonStyle(.plain)
                .disabled(vm.isCollecting)
                .keyboardShortcut("s", modifiers: .command)
                .help(vm.isCollected ? "已收藏（含当前语境）" : "收藏到生词本并保存当前语境 ⌘S")

                LFIconButton(
                    systemImage: vm.isPinned ? "pin.fill" : "pin",
                    tooltip: vm.isPinned ? "取消固定 ⌘P" : "固定浮窗 ⌘P",
                    tint: LFColor.textTertiary,
                    active: vm.isPinned,
                    size: 22,
                    iconSize: 10
                ) {
                    vm.isPinned.toggle()
                }
                .keyboardShortcut("p", modifiers: .command)

                LFIconButton(
                    systemImage: "xmark",
                    tooltip: "关闭浮窗 Esc",
                    tint: LFColor.textTertiary,
                    size: 22,
                    iconSize: 10
                ) {
                    NotificationCenter.default.post(name: .lexiflowClosePanel, object: nil)
                }
            }

            // 第二行：英 ['...'] 🔊   美 ['...'] 🔊（优先有道音标）
            if let entry = vm.wordEntry {
                let ukIPA = vm.youdaoWordDetail?.phoneticUK ?? entry.phoneticUK ?? vm.youdaoWordDetail?.phoneticUS ?? entry.phoneticUS
                let usIPA = vm.youdaoWordDetail?.phoneticUS ?? entry.phoneticUS ?? vm.youdaoWordDetail?.phoneticUK ?? entry.phoneticUK
                HStack(spacing: LFSpacing.md) {
                    Button {
                        vm.speakWord(accent: "uk")
                    } label: {
                        HStack(spacing: 4) {
                            Text(ukIPA.map { "英 [\($0)]" } ?? "英")
                                .font(LFFont.footnote(scale: scale))
                                .foregroundStyle(LFColor.textSecondary)
                                .lineLimit(1)
                            Image(systemName: "speaker.wave.2")
                                .font(LFFont.caption(scale: scale))
                                .foregroundStyle(LFColor.accent)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("英式发音")

                    Button {
                        vm.speakWord(accent: "us")
                    } label: {
                        HStack(spacing: 4) {
                            Text(usIPA.map { "美 [\($0)]" } ?? "美")
                                .font(LFFont.footnote(scale: scale))
                                .foregroundStyle(LFColor.textSecondary)
                                .lineLimit(1)
                            Image(systemName: "speaker.wave.2")
                                .font(LFFont.caption(scale: scale))
                                .foregroundStyle(LFColor.accent)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("美式发音")

                    if vm.youdaoWordDetail != nil {
                        Spacer(minLength: 4)
                        Text("有道")
                            .font(LFFont.caption(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.accentSoftText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(LFColor.accentSoft)
                            .clipShape(Capsule())
                    }
                }
            }

            if let resolution = vm.resolution, resolution.matchedBy != .exact,
               let lemma = resolution.lemma, lemma != vm.query.trimmed {
                Label("原形：\(lemma)", systemImage: "arrow.turn.down.right")
                    .font(LFFont.caption(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.accent)
            }

            // 主体：优先展示有道词典释义，离线/加载中回退本地词典
            if let yd = vm.youdaoWordDetail, !yd.zhDefinitions.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(yd.zhDefinitions.prefix(5).enumerated()), id: \.offset) { _, sense in
                        Text(sense.pos.isEmpty ? sense.text : "\(sense.pos) \(sense.text)")
                            .font(LFFont.callout(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                .padding(.top, 2)
            } else if let entry = vm.wordEntry {
                let zhGroups = DictionaryDefinitionFormatter.parseChinese(entry.definitionZH)
                if !zhGroups.isEmpty {
                    DefinitionListView(groups: Array(zhGroups.prefix(4)), compact: true, maxSensesPerGroup: 5)
                        .padding(.top, 2)
                } else if let en = entry.definitionEN, !en.isEmpty {
                    Text(en)
                        .font(LFFont.callout(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if !vm.systemGroups.isEmpty {
                DefinitionListView(groups: Array(vm.systemGroups.prefix(4)), compact: true, maxSensesPerGroup: 4)
            }

            if let status = vm.statusMessage, !status.isEmpty {
                Text(status)
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.success)
            }
        }
    }

    private var contextEditorCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            LFOverline(title: "再存一句语境")
            TextField("输入或粘贴包含该词的句子…", text: $vm.contextDraft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(LFFont.callout(scale: scale))
                .lineLimit(2...4)
                .padding(8)
                .background(LFColor.surfaceSunken)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                        .stroke(LFColor.borderDefault, lineWidth: 1)
                )
            HStack(spacing: LFSpacing.sm) {
                Button("取消") {
                    vm.isAddingContext = false
                    vm.contextDraft = ""
                }
                .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                Spacer()
                Button("保存语境") {
                    vm.saveContextDraft()
                }
                .buttonStyle(LFButtonStyle(variant: .primary, size: .small))
                .disabled(vm.contextDraft.trimmed.isEmpty || vm.isCollecting)
            }
        }
        .padding(LFSpacing.sm)
        .background(LFColor.fill)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
    }

    private func pronunciationMiniChip(_ label: String, accent: String) -> some View {
        Button {
            vm.speakWord(accent: accent)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(LFColor.accent)
                Text(label)
                    .font(LFFont.caption(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.textSecondary)
            }
            .padding(.horizontal, 6)
            .frame(height: 22)
            .background(LFColor.fill)
            .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("朗读 \(label)")
    }

    // MARK: - Sentence Section

    private var sentenceSection: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            if let cleaned = vm.cleaned, cleaned.wasCleaned {
                HStack(spacing: 6) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 11))
                        .foregroundStyle(LFColor.info)
                    Text(cleaned.summary)
                        .font(LFFont.caption(scale: scale, weight: .regular))
                        .foregroundStyle(LFColor.info)
                        .lineLimit(1)
                    Spacer()
                    Button("撤销") { vm.undoCleaning() }
                        .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                }
            }

            // 中文词语划词：展示原文 + 拼音 + Google 中译英结果（离线/失败时回退有道）
            let googleEntries = vm.zhExtraEntries
            let displayZhEntries: [YoudaoChineseDetail.Entry] = {
                let primary = !googleEntries.isEmpty ? googleEntries : (vm.youdaoChineseDetail?.entries ?? [])
                var list: [YoudaoChineseDetail.Entry] = []
                var seen = Set<String>()
                for item in primary {
                    let key = item.word.lowercased()
                    guard !seen.contains(key) else { continue }
                    seen.insert(key)
                    list.append(item)
                    if list.count >= 10 { break }
                }
                return list
            }()
            if vm.translationPair == .zhToEn, (!displayZhEntries.isEmpty || !(vm.youdaoChineseDetail?.isEmpty ?? true)) {
                let ydZh = vm.youdaoChineseDetail
                HStack(alignment: .firstTextBaseline, spacing: LFSpacing.sm) {
                    Text(vm.cleaned?.text ?? vm.query)
                        .font(LFFont.wordCompact(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                    if let pinyin = ydZh?.pinyin, !pinyin.isEmpty {
                        Text("[\(pinyin)]")
                            .font(LFFont.footnote(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(!googleEntries.isEmpty ? "Google" : "有道")
                        .font(LFFont.caption(scale: scale, weight: .medium))
                        .foregroundStyle(LFColor.accentSoftText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(LFColor.accentSoft)
                        .clipShape(Capsule())
                }

                if let translation = vm.translation, !translation.isEmpty,
                   !displayZhEntries.contains(where: { $0.word.caseInsensitiveCompare(translation.trimmed) == .orderedSame }) {
                    HStack(spacing: LFSpacing.xs) {
                        Text(translation)
                            .font(LFFont.callout(scale: scale, weight: .semibold))
                            .foregroundStyle(LFColor.accent)
                            .textSelection(.enabled)
                        Button {
                            vm.speakEnglishTerm(translation)
                        } label: {
                            Image(systemName: "speaker.wave.2")
                                .font(LFFont.caption(scale: scale))
                                .foregroundStyle(LFColor.accent)
                        }
                        .buttonStyle(.plain)
                        .help("朗读 \(translation)")
                    }
                }

                if !displayZhEntries.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(displayZhEntries.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: LFSpacing.xs) {
                                    if !item.pos.isEmpty {
                                        Text(item.pos)
                                            .font(LFFont.caption(scale: scale, weight: .medium))
                                            .foregroundStyle(LFColor.textTertiary)
                                    }
                                    Text(item.word)
                                        .font(LFFont.callout(scale: scale, weight: .semibold))
                                        .foregroundStyle(LFColor.textPrimary)
                                        .textSelection(.enabled)
                                    Button {
                                        vm.speakEnglishTerm(item.word)
                                    } label: {
                                        Image(systemName: "speaker.wave.2")
                                            .font(LFFont.caption(scale: scale))
                                            .foregroundStyle(LFColor.accent)
                                    }
                                    .buttonStyle(.plain)
                                    .help("朗读 \(item.word)")
                                }
                                if !item.gloss.isEmpty {
                                    Text(item.gloss)
                                        .font(LFFont.footnote(scale: scale))
                                        .foregroundStyle(LFColor.textSecondary)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
            } else {
                let baseText = vm.cleaned?.text ?? vm.query
                let issues = vm.translationPair == .enToZh ? vm.sentenceRevisionIssues : []
                let revised = issues.isEmpty ? baseText : RevisionEngine.applyAll(issues: issues, to: baseText)

                // 1. 原文
                VStack(alignment: .leading, spacing: 3) {
                    if !issues.isEmpty {
                        Text("原文")
                            .font(LFFont.caption(scale: scale, weight: .semibold))
                            .foregroundStyle(LFColor.textTertiary)
                    }
                    Text(baseText)
                        .font(LFFont.body(scale: scale, serif: true))
                        .foregroundStyle(LFColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }

                // 2. 正确句子（有错误时紧贴原文下方高亮展示）
                if !issues.isEmpty, revised != baseText {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: LFSpacing.xs) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(LFFont.caption(scale: scale))
                                .foregroundStyle(LFColor.success)
                            Text("正确句子")
                                .font(LFFont.caption(scale: scale, weight: .semibold))
                                .foregroundStyle(LFColor.success)
                            Spacer(minLength: 4)
                            Button {
                                vm.speakEnglishTerm(revised)
                            } label: {
                                Image(systemName: "speaker.wave.2")
                                    .font(LFFont.caption(scale: scale))
                                    .foregroundStyle(LFColor.success)
                            }
                            .buttonStyle(.plain)
                            .help("朗读正确句子")
                        }
                        Text(revised)
                            .font(LFFont.body(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    .padding(LFSpacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LFColor.tint(LFColor.success, .subtle))
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                            .stroke(LFColor.tint(LFColor.success, .soft), lineWidth: 1)
                    )
                }

                LFColor.borderSubtle.frame(height: 1)

                // 3. 中文译文
                if let translation = vm.translation, !translation.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        if !issues.isEmpty {
                            Text("中文")
                                .font(LFFont.caption(scale: scale, weight: .semibold))
                                .foregroundStyle(LFColor.textTertiary)
                        }
                        Text(translation)
                            .font(LFFont.bodyLarge(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                            .lfBodyLargeLineSpacing()
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                } else if vm.isTranslating {
                    VStack(alignment: .leading, spacing: 6) {
                        LFSkeletonBlock(width: 260, height: 14)
                        LFSkeletonBlock(width: 190, height: 14)
                    }
                }

                // 4. 一共有几个错误 + 5. 错误明细 + 6. 功能键
                if !issues.isEmpty {
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        HStack(spacing: LFSpacing.xs) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(LFFont.caption(scale: scale))
                                .foregroundStyle(LFColor.warning)
                            Text("共发现 \(issues.count) 处错误")
                                .font(LFFont.callout(scale: scale, weight: .semibold))
                                .foregroundStyle(LFColor.textPrimary)
                            Spacer(minLength: 4)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(issues.enumerated()), id: \.element.id) { idx, issue in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text("\(idx + 1).")
                                            .font(LFFont.caption(scale: scale, weight: .semibold))
                                            .foregroundStyle(LFColor.textTertiary)
                                        Text(issue.originalText)
                                            .font(LFFont.callout(scale: scale, weight: .medium))
                                            .strikethrough(true, color: LFColor.danger)
                                            .foregroundStyle(LFColor.danger)
                                        if let rep = issue.replacements.first {
                                            Text("→")
                                                .font(LFFont.caption(scale: scale))
                                                .foregroundStyle(LFColor.textTertiary)
                                            Text(rep)
                                                .font(LFFont.callout(scale: scale, weight: .semibold))
                                                .foregroundStyle(LFColor.success)
                                        }
                                        Spacer(minLength: 4)
                                        Text(issue.category.displayName)
                                            .font(LFFont.caption(scale: scale, weight: .medium))
                                            .foregroundStyle(LFColor.accentSoftText)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(LFColor.accentSoft)
                                            .clipShape(Capsule())
                                    }
                                    if !issue.message.isEmpty {
                                        Text(issue.message)
                                            .font(LFFont.footnote(scale: scale))
                                            .foregroundStyle(LFColor.textSecondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .padding(.leading, 18)
                                    }
                                }
                                if idx < issues.count - 1 {
                                    LFColor.borderSubtle.frame(height: 1)
                                }
                            }
                        }
                        .padding(LFSpacing.sm)
                        .background(LFColor.fill)
                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))

                        HStack(spacing: LFSpacing.sm) {
                            if revised != baseText {
                                Button("替换原文") {
                                    vm.replaceInOriginalApp(with: revised)
                                }
                                .buttonStyle(LFButtonStyle(variant: .primary, size: .small))

                                Button("复制正确句") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(revised, forType: .string)
                                    vm.statusMessage = "已复制正确句子"
                                }
                                .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                            }
                            Spacer(minLength: 4)
                            Button("在修订页打开") {
                                vm.openRevisionInMainWindow()
                            }
                            .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                        }
                    }
                }
            }
        }
    }

    // MARK: - In-Place Revision Section (⌥R)

    private var revisionSection: some View {
        let baseText = vm.revisionResult?.originalText ?? vm.query.trimmed
        let issues = vm.revisionResult?.issues ?? []
        let revised = RevisionEngine.applyAll(issues: issues, to: baseText)

        return VStack(alignment: .leading, spacing: LFSpacing.sm) {
            HStack(spacing: LFSpacing.xs) {
                Image(systemName: "checkmark.bubble.fill")
                    .font(LFFont.callout(scale: scale))
                    .foregroundStyle(LFColor.accent)
                Text("原地修订")
                    .font(LFFont.callout(scale: scale, weight: .semibold))
                    .foregroundStyle(LFColor.textPrimary)
                if vm.isCheckingRevision {
                    ProgressView().controlSize(.mini)
                }
                Spacer(minLength: 4)
                if let sources = vm.revisionResult?.activeSources {
                    ForEach(sources, id: \.self) { src in
                        Text(src.displayName)
                            .font(LFFont.caption(scale: scale, weight: .medium))
                            .foregroundStyle(LFColor.accentSoftText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(LFColor.accentSoft)
                            .clipShape(Capsule())
                    }
                }
                LFIconButton(
                    systemImage: "xmark",
                    tooltip: "关闭浮窗 Esc",
                    tint: LFColor.textTertiary,
                    size: 22,
                    iconSize: 10
                ) {
                    NotificationCenter.default.post(name: .lexiflowClosePanel, object: nil)
                }
            }

            if issues.isEmpty && !vm.isCheckingRevision {
                HStack(spacing: LFSpacing.xs) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(LFColor.success)
                    Text("未发现拼写或语法问题，表达流畅。")
                        .font(LFFont.callout(scale: scale))
                        .foregroundStyle(LFColor.textPrimary)
                }
                .padding(.vertical, 4)
            } else {
                Text(buildCompactRevisionDiff(text: baseText, issues: issues))
                    .font(LFFont.body(scale: scale))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                VStack(alignment: .leading, spacing: 4) {
                    ForEach(issues.prefix(3)) { issue in
                        HStack(spacing: 4) {
                            Text(issue.originalText)
                                .font(LFFont.footnote(scale: scale))
                                .strikethrough(true, color: LFColor.danger)
                                .foregroundStyle(LFColor.danger)
                            if let rep = issue.replacements.first {
                                Text("→")
                                    .font(LFFont.caption(scale: scale))
                                    .foregroundStyle(LFColor.textTertiary)
                                Text(rep)
                                    .font(LFFont.footnote(scale: scale, weight: .semibold))
                                    .foregroundStyle(LFColor.success)
                            }
                            Spacer(minLength: 4)
                            Text(issue.category.displayName)
                                .font(LFFont.caption(scale: scale))
                                .foregroundStyle(LFColor.textTertiary)
                        }
                    }
                }
                .padding(LFSpacing.sm)
                .background(LFColor.fill)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))

                HStack(spacing: LFSpacing.sm) {
                    if revised != baseText {
                        Button("替换原文") {
                            vm.replaceInOriginalApp(with: revised)
                        }
                        .buttonStyle(LFButtonStyle(variant: .primary, size: .small))
                    }
                    Button("复制修订稿") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(revised, forType: .string)
                        vm.statusMessage = "已复制修订稿"
                    }
                    .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                    Spacer()
                    Button("在主窗口展开") {
                        vm.openRevisionInMainWindow()
                    }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                }
            }
        }
    }

    private func buildCompactRevisionDiff(text: String, issues: [RevisionIssue]) -> AttributedString {
        let ns = text as NSString
        var out = AttributedString()
        var cursor = 0
        for issue in issues {
            guard issue.offset >= cursor, issue.offset + issue.length <= ns.length else { continue }
            if issue.offset > cursor {
                var plain = AttributedString(ns.substring(with: NSRange(location: cursor, length: issue.offset - cursor)))
                plain.foregroundColor = LFColor.textPrimary
                out.append(plain)
            }
            var removed = AttributedString(issue.originalText)
            removed.foregroundColor = LFColor.danger
            removed.strikethroughStyle = .single
            out.append(removed)
            if let rep = issue.replacements.first, !rep.isEmpty {
                out.append(AttributedString(" "))
                var added = AttributedString(rep)
                added.foregroundColor = LFColor.success
                added.inlinePresentationIntent = .stronglyEmphasized
                out.append(added)
            }
            cursor = issue.offset + issue.length
        }
        if cursor < ns.length {
            var tail = AttributedString(ns.substring(from: cursor))
            tail.foregroundColor = LFColor.textPrimary
            out.append(tail)
        }
        return out
    }

    // MARK: - Post-Collect Strip & Fixed Bottom Bar (44pt)

    private var postCollectStrip: some View {
        HStack(spacing: LFSpacing.sm) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(LFColor.success)
            Text(vm.statusMessage?.isEmpty == false ? vm.statusMessage! : "已加入生词本")
                .font(LFFont.caption(scale: scale, weight: .medium))
                .foregroundStyle(LFColor.accentSoftText)
                .lineLimit(1)
            Spacer()
            Button("去复习") { vm.openReview() }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            Button("生词本") { vm.openVocabulary() }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            if vm.lastCollectedIsNew {
                Button("撤销") { vm.undoCollect() }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 32)
        .background(LFColor.accentSoft)
    }

    private var bottomActionBar: some View {
        HStack(spacing: LFSpacing.sm) {
            Button {
                vm.openInMainWindow()
            } label: {
                Text("详细")
                    .font(LFFont.callout(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.accent)
                    .padding(.horizontal, LFSpacing.sm)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .command)
            .help("在主窗口展开详情 ⌘↩")

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Text("划译")
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                Toggle("", isOn: Binding(
                    get: { vm.doubleClickLookupEnabled },
                    set: { vm.setDoubleClickLookupEnabled($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .help("开启或关闭划词翻译功能")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
    }
}
