import SwiftUI
import AppKit
import LexiFlowCore

struct RevisionView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale

    @State private var inputText = ""
    @State private var language = "en-US"
    @State private var result: RevisionResult?
    @State private var ignoredIDs = Set<String>()
    @State private var isChecking = false
    @State private var isCheckingServer = false
    @State private var errorMessage: String?
    @State private var checkGeneration = 0

    private var activeIssues: [RevisionIssue] {
        (result?.issues ?? []).filter { !ignoredIDs.contains($0.id) }
    }

    private var revisedPreviewText: String {
        RevisionEngine.applyAll(issues: activeIssues, to: inputText)
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Rectangle().fill(LFColor.borderSubtle).frame(height: 1)
            GeometryReader { proxy in
                let isWide = proxy.size.width >= 820
                if isWide {
                    HStack(spacing: 0) {
                        inputPane
                            .frame(width: max(320, proxy.size.width * 0.44))
                        Rectangle().fill(LFColor.borderSubtle).frame(width: 1)
                        outputPane
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    VStack(spacing: 0) {
                        inputPane
                            .frame(height: max(180, proxy.size.height * 0.38))
                        Rectangle().fill(LFColor.borderSubtle).frame(height: 1)
                        outputPane
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .background(LFColor.bgWindow)
    }

    // MARK: - Top Toolbar

    private var toolbar: some View {
        HStack(spacing: LFSpacing.sm) {
            Picker("语言", selection: $language) {
                Text("English (US)").tag("en-US")
                Text("English (GB)").tag("en-GB")
                Text("自动检测").tag("auto")
                Text("简体中文").tag("zh-CN")
            }
            .labelsHidden()
            .frame(width: 132)

            Button("填入示例") {
                inputText = "She don't have many informations about this project, and we need to make a progress before Friday."
                runCheck()
            }
            .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))

            Spacer(minLength: LFSpacing.sm)

            if !activeIssues.isEmpty {
                Button("全部采纳 (\(activeIssues.filter { !$0.replacements.isEmpty }.count))") {
                    applyAllIssues()
                }
                .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
            }

            if !inputText.trimmed.isEmpty {
                Button("复制修订稿") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(revisedPreviewText, forType: .string)
                    appModel.showToast("已复制修订稿")
                }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            }

            Button {
                runCheck()
            } label: {
                HStack(spacing: 6) {
                    if isChecking {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "checkmark.bubble")
                    }
                    Text(isChecking ? "检查中…" : "检查修订")
                }
            }
            .buttonStyle(LFButtonStyle(variant: .primary, size: .small))
            .disabled(inputText.trimmed.isEmpty || isChecking)
        }
        .padding(.horizontal, LFSpacing.lg)
        .padding(.vertical, LFSpacing.sm)
        .background(LFColor.surface)
    }

    // MARK: - Input Pane

    private var inputPane: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                if inputText.isEmpty {
                    Text("输入或粘贴需要改错与润色的英文句子或段落…\n按 ⌘↩ 立即检查拼写、语法与搭配问题")
                        .font(LFFont.body(scale: scale))
                        .foregroundStyle(LFColor.textTertiary)
                        .padding(.top, 12)
                        .padding(.leading, 12)
                        .allowsHitTesting(false)
                }
                SourceTextEditor(
                    text: $inputText,
                    onSubmit: { runCheck() }
                )
                .padding(.horizontal, LFSpacing.xs)
                .padding(.vertical, LFSpacing.xs)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: inputText) {
                await runInstantHarperCheck()
            }

            Rectangle().fill(LFColor.borderSubtle).frame(height: 1)

            HStack(spacing: LFSpacing.sm) {
                Text("\(inputText.count) 字符")
                    .font(LFFont.caption(scale: scale))
                    .foregroundStyle(LFColor.textTertiary)
                Spacer()
                if !inputText.isEmpty {
                    Button("清空") {
                        inputText = ""
                        result = nil
                        ignoredIDs.removeAll()
                        errorMessage = nil
                    }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                }
            }
            .padding(.horizontal, LFSpacing.md)
            .padding(.vertical, LFSpacing.xs)
            .background(LFColor.surface)
        }
    }

    // MARK: - Output Pane

    private var outputPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LFSpacing.md) {
                if let errorMessage {
                    LFInlineError(message: errorMessage, isWarning: true, actionTitle: "重试") {
                        runCheck()
                    }
                }

                if isChecking && result == nil {
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        HStack(spacing: LFSpacing.sm) {
                            ProgressView().controlSize(.small)
                            Text("正在通过 LanguageTool 检查拼写、语法与表达…")
                                .font(LFFont.callout(scale: scale))
                                .foregroundStyle(LFColor.textSecondary)
                        }
                        LFSkeletonBlock(width: 320, height: 16)
                        LFSkeletonBlock(width: 240, height: 16)
                    }
                    .padding(LFSpacing.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LFColor.surface)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous))
                } else if let result {
                    summaryBar(result: result)
                    diffPreviewCard
                    if activeIssues.isEmpty {
                        HStack(spacing: LFSpacing.sm) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(LFColor.success)
                            Text("未发现明显拼写或语法问题，表达流畅。")
                                .font(LFFont.callout(scale: scale, weight: .medium))
                                .foregroundStyle(LFColor.textPrimary)
                        }
                        .padding(LFSpacing.lg)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(LFColor.surface)
                        .clipShape(RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous)
                                .stroke(LFColor.borderSubtle, lineWidth: 1)
                        )
                    } else {
                        VStack(alignment: .leading, spacing: LFSpacing.sm) {
                            ForEach(activeIssues) { issue in
                                issueCard(issue)
                            }
                        }
                    }
                } else if errorMessage == nil {
                    VStack(spacing: LFSpacing.md) {
                        Image(systemName: "checkmark.bubble")
                            .font(.system(size: 32))
                            .foregroundStyle(LFColor.accent)
                        Text("英文修订与改错")
                            .font(LFFont.title3(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                        Text("支持拼写、语法、用词搭配与风格检查；红删绿增直观对比，一键采纳或存入复习。")
                            .font(LFFont.callout(scale: scale))
                            .foregroundStyle(LFColor.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 360)
                        Button("填入示例并体验") {
                            inputText = "She don't have many informations about this project, and we need to make a progress before Friday."
                            runCheck()
                        }
                        .buttonStyle(LFButtonStyle(variant: .primary, size: .regular))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, LFSpacing.xxl)
                }
            }
            .padding(LFSpacing.lg)
        }
    }

    private func summaryBar(result: RevisionResult) -> some View {
        HStack(spacing: LFSpacing.sm) {
            Text(activeIssues.isEmpty ? "检查完成 · 0 处建议" : "发现 \(activeIssues.count) 处可修订项")
                .font(LFFont.callout(scale: scale, weight: .semibold))
                .foregroundStyle(LFColor.textPrimary)

            Spacer()

            ForEach(result.activeSources, id: \.self) { src in
                Text(src.displayName)
                    .font(LFFont.caption(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.accentSoftText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(LFColor.accentSoft)
                    .clipShape(Capsule())
            }
        }
    }

    private var diffPreviewCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            LFOverline(title: "修订对比预览（红删绿增）")
            Text(buildDiffAttributedString())
                .font(LFFont.body(scale: scale))
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(LFSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LFColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous)
                .stroke(LFColor.borderSubtle, lineWidth: 1)
        )
    }

    private func issueCard(_ issue: RevisionIssue) -> some View {
        let tint = categoryColor(issue.category)
        return VStack(alignment: .leading, spacing: LFSpacing.sm) {
            HStack(spacing: LFSpacing.sm) {
                Text(issue.category.displayName)
                    .font(LFFont.caption(scale: scale, weight: .semibold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(LFColor.tint(tint, .soft))
                    .clipShape(Capsule())

                Text(issue.originalText)
                    .font(LFFont.callout(scale: scale, weight: .medium))
                    .strikethrough(true, color: LFColor.danger)
                    .foregroundStyle(LFColor.danger)
                    .lineLimit(1)

                Spacer()

                Text(issue.source.displayName)
                    .font(LFFont.caption(scale: scale))
                    .foregroundStyle(LFColor.textTertiary)
            }

            if !issue.message.isEmpty {
                Text(issue.message)
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !issue.replacements.isEmpty {
                HStack(spacing: LFSpacing.xs) {
                    ForEach(issue.replacements.prefix(4), id: \.self) { rep in
                        Button {
                            applySingleIssue(issue, replacement: rep)
                        } label: {
                            Text(rep)
                                .font(LFFont.callout(scale: scale, weight: .semibold))
                                .foregroundStyle(LFColor.success)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(LFColor.tint(LFColor.success, .soft))
                                .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("点击替换为「\(rep)」")
                    }
                    Spacer(minLength: 4)
                }
            }

            HStack(spacing: LFSpacing.sm) {
                Spacer()
                Button("忽略") {
                    ignoredIDs.insert(issue.id)
                }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))

                Button("存入复习") {
                    saveIssueToReview(issue)
                }
                .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
            }
        }
        .padding(LFSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LFColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                .stroke(LFColor.borderSubtle, lineWidth: 1)
        )
    }

    // MARK: - Actions & Helpers

    private func categoryColor(_ category: RevisionCategory) -> Color {
        switch category {
        case .spelling, .grammar: return LFColor.danger
        case .wordChoice: return LFColor.warning
        case .style: return LFColor.info
        }
    }

    private func buildDiffAttributedString() -> AttributedString {
        let ns = inputText as NSString
        var output = AttributedString()
        var cursor = 0
        for issue in activeIssues {
            guard issue.offset >= cursor, issue.offset + issue.length <= ns.length else { continue }
            if issue.offset > cursor {
                var plain = AttributedString(ns.substring(with: NSRange(location: cursor, length: issue.offset - cursor)))
                plain.foregroundColor = LFColor.textPrimary
                output.append(plain)
            }
            var removed = AttributedString(issue.originalText)
            removed.foregroundColor = LFColor.danger
            removed.strikethroughStyle = .single
            output.append(removed)

            if let rep = issue.replacements.first, !rep.isEmpty {
                let space = AttributedString(" ")
                output.append(space)
                var added = AttributedString(rep)
                added.foregroundColor = LFColor.success
                added.inlinePresentationIntent = .stronglyEmphasized
                output.append(added)
            }
            cursor = issue.offset + issue.length
        }
        if cursor < ns.length {
            var tail = AttributedString(ns.substring(from: cursor))
            tail.foregroundColor = LFColor.textPrimary
            output.append(tail)
        }
        return output
    }

    private func runInstantHarperCheck() async {
        let text = inputText
        guard !text.trimmed.isEmpty else {
            result = nil
            errorMessage = nil
            return
        }
        try? await Task.sleep(nanoseconds: 120_000_000)
        guard !Task.isCancelled, inputText == text else { return }
        let lang = language
        let localRes = await Task.detached(priority: .userInitiated) {
            HarperLocalClient.check(text: text, language: lang)
        }.value
        guard !Task.isCancelled, inputText == text else { return }
        // 若当前已有同一文本的 LanguageTool 结果，则不覆盖；否则立即展示本地 Harper 毫秒结果
        if result?.originalText != text || !(result?.activeSources.contains(.languageTool) ?? false) {
            result = localRes
        }
    }

    private func runCheck() {
        let text = inputText
        guard !text.trimmed.isEmpty else { return }
        checkGeneration += 1
        let gen = checkGeneration
        isChecking = true
        isCheckingServer = true
        errorMessage = nil
        ignoredIDs.removeAll()
        let endpoint = appModel.prefs.languageToolEndpoint.trimmed.isEmpty
            ? LanguageToolClient.defaultEndpoint
            : appModel.prefs.languageToolEndpoint.trimmed
        let lang = language

        Task {
            // 1. 先跑本地 Harper（<10ms 离线秒出）
            let harperRes = await Task.detached(priority: .userInitiated) {
                HarperLocalClient.check(text: text, language: lang)
            }.value
            await MainActor.run {
                guard self.checkGeneration == gen else { return }
                self.result = harperRes
            }

            // 2. 再异步请求服务端 LanguageTool 并与本地 Harper 去重合并
            do {
                let ltRes = try await LanguageToolClient.check(text: text, language: lang, endpoint: endpoint)
                let mergedIssues = RevisionEngine.mergeIssues([harperRes.issues, ltRes.issues])
                let merged = RevisionResult(
                    originalText: text,
                    issues: mergedIssues,
                    activeSources: [.harperLocal, .languageTool]
                )
                await MainActor.run {
                    guard self.checkGeneration == gen else { return }
                    self.result = merged
                    self.isChecking = false
                    self.isCheckingServer = false
                }
            } catch {
                await MainActor.run {
                    guard self.checkGeneration == gen else { return }
                    self.errorMessage = "服务端深度修订暂不可用（\(error.localizedDescription)），已保留本地 Harper 离线结果"
                    self.isChecking = false
                    self.isCheckingServer = false
                }
            }
        }
    }

    private func applySingleIssue(_ issue: RevisionIssue, replacement: String) {
        inputText = RevisionEngine.apply(issue: issue, replacement: replacement, to: inputText)
        runCheck()
    }

    private func applyAllIssues() {
        inputText = RevisionEngine.applyAll(issues: activeIssues, to: inputText)
        runCheck()
    }

    private func saveIssueToReview(_ issue: RevisionIssue) {
        let corrected = issue.replacements.first.map {
            RevisionEngine.apply(issue: issue, replacement: $0, to: inputText)
        } ?? inputText
        let note = "[\(issue.category.displayName)] \(issue.originalText) → \(issue.replacements.first ?? "")：\(issue.message)"
        Task {
            guard let store = appModel.userStore else { return }
            _ = try? await store.saveSentence(
                text: inputText,
                translation: "\(corrected)\n\(note)",
                sourceApp: "LexiFlow 修订"
            )
            await appModel.refreshSavedSentences()
            appModel.showToast("已存入「收藏句子」复习记录")
        }
    }
}
