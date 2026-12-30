import SwiftUI
import AppKit
import LexiFlowCore

/// AI 助手侧边检查器（独立观察 `AIAssistantModel`，流式输出零影响主页面重绘）。
struct AIAssistantView: View {
    @EnvironmentObject var appModel: AppModel
    @ObservedObject var ai: AIAssistantModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var isSheetFallback: Bool = false

    @State private var showContextEditor = false
    @State private var expandConfirmPreview = false
    @State private var forceRegenerate = false
    @State private var copied = false
    @State private var cursorVisible = true

    private var provider: AIProviderKind { ai.providerKind(from: appModel.prefs) }
    private var isConfigured: Bool { ai.isReady(prefs: appModel.prefs) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(LFColor.ai)
                .frame(height: 2)

            header
                .padding(.horizontal, LFSpacing.lg)
                .padding(.vertical, LFSpacing.md)

            Divider().overlay(LFColor.borderSubtle)

            ScrollView {
                VStack(alignment: .leading, spacing: LFSpacing.md) {
                    if !isConfigured {
                        configurationNotice
                    }
                    taskRow
                    inputEditor
                    contextSection
                    actionRow
                    if ai.awaitingConfirmation {
                        inlineConfirmCard
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    if let error = ai.error, !error.isEmpty {
                        LFInlineError(message: error, actionTitle: "重试") {
                            requestGeneration(regenerate: forceRegenerate)
                        }
                    }
                    outputCard
                }
                .padding(LFSpacing.lg)
            }
        }
        .frame(
            minWidth: isSheetFallback ? 520 : 320,
            idealWidth: isSheetFallback ? 620 : 360,
            maxWidth: isSheetFallback ? 720 : 420,
            minHeight: isSheetFallback ? 560 : nil,
            maxHeight: .infinity
        )
        .background(LFColor.bgWindow)
        .onAppear {
            showContextEditor = !ai.context.trimmed.isEmpty
        }
        .onChange(of: ai.context) { _, newValue in
            if !newValue.trimmed.isEmpty { showContextEditor = true }
        }
        .task(id: ai.isStreaming) {
            guard ai.isStreaming, !reduceMotion else {
                cursorVisible = false
                return
            }
            cursorVisible = true
            while ai.isStreaming && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                if !Task.isCancelled { cursorVisible.toggle() }
            }
            cursorVisible = false
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: LFSpacing.sm) {
            Image(systemName: "sparkles")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LFColor.ai)
            Text("AI 助手")
                .font(LFFont.title3(scale: scale))
                .foregroundStyle(LFColor.textPrimary)
            let badgeText = provider == .embedded ? "离线 0.6B" : (provider == .ollama ? "本地" : "BYOK")
            LFBadge(style: .custom(text: badgeText, color: LFColor.ai))
            Spacer()
            LFIconButton(systemImage: "gearshape", tooltip: "打开 AI 设置", iconSize: 13) {
                if isSheetFallback { appModel.showAIAssistant = false }
                appModel.openSettings(category: .ai)
            }
            LFIconButton(systemImage: "xmark", tooltip: "关闭 AI 助手", iconSize: 12) {
                ai.cancel()
                appModel.showAIAssistant = false
            }
        }
    }

    // MARK: - Concise Configuration Notice (all configuration lives in Settings)

    private var configurationNotice: some View {
        LFInlineError(message: configurationNoticeMessage, isWarning: true, actionTitle: "前往设置") {
            if isSheetFallback { appModel.showAIAssistant = false }
            appModel.openSettings(category: .ai)
        }
    }

    private var configurationNoticeMessage: String {
        if provider == .embedded {
            return "内置 0.6B 模型尚未下载（约 397 MB），请前往设置 → AI 助手下载或切换引擎。"
        }
        return "尚未在设置中配置 API Key，请前往设置 → AI 助手填写密钥。"
    }

    // MARK: - Task & Input

    private var taskRow: some View {
        HStack(spacing: LFSpacing.sm) {
            Picker("AI 任务", selection: $ai.task) {
                ForEach(AITaskType.allCases) { task in
                    Label(task.shortTitle, systemImage: task.systemImage).tag(task)
                }
            }
            .labelsHidden()
            Spacer(minLength: 4)
            Text(ai.activeModelName(from: appModel.prefs))
                .font(LFFont.caption(scale: scale, weight: .medium))
                .foregroundStyle(LFColor.textTertiary)
                .lineLimit(1)
        }
    }

    private var inputEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                LFOverline(title: "输入")
                Spacer()
                if canPullActiveContext {
                    Button {
                        pullActiveContext()
                    } label: {
                        Label("填入当前词/句", systemImage: "arrow.down.doc")
                    }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                }
            }
            ZStack(alignment: .topLeading) {
                if ai.input.isEmpty {
                    Text(ai.task.inputPlaceholder)
                        .font(LFFont.callout(scale: scale))
                        .foregroundStyle(LFColor.textDisabled)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $ai.input)
                    .font(LFFont.callout(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(minHeight: 72, maxHeight: 112)
            }
            .background(LFColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                    .stroke(LFColor.borderDefault, lineWidth: 1)
            )
        }
    }

    private var contextSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                    showContextEditor.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(showContextEditor ? 90 : 0))
                    Text("上下文 / 参考内容（可选）")
                        .font(LFFont.footnote(scale: scale, weight: .medium))
                    Spacer()
                }
                .foregroundStyle(LFColor.textSecondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showContextEditor {
                TextEditor(text: $ai.context)
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(minHeight: 54, maxHeight: 86)
                    .background(LFColor.surface)
                    .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                            .stroke(LFColor.borderSubtle, lineWidth: 1)
                    )
                    .transition(.opacity)
            }
        }
    }

    private var actionRow: some View {
        HStack(spacing: LFSpacing.sm) {
            if ai.isStreaming {
                Button {
                    ai.cancel()
                } label: {
                    Label("停止生成", systemImage: "stop.fill")
                }
                .buttonStyle(LFButtonStyle(variant: .danger, size: .regular, fullWidth: true))
            } else {
                Button {
                    requestGeneration(regenerate: false)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                        Text("生成")
                        LFKeycap(text: "⌘↩", onAccent: true)
                    }
                }
                .buttonStyle(LFButtonStyle(variant: .primary, size: .regular, fullWidth: true))
                .disabled(ai.input.trimmed.isEmpty || (!isConfigured && !ai.isStreaming))
                .keyboardShortcut(.return, modifiers: .command)
            }

            if !ai.isStreaming && !ai.output.isEmpty {
                LFIconButton(systemImage: "arrow.clockwise", tooltip: "跳过缓存重新生成", iconSize: 13) {
                    requestGeneration(regenerate: true)
                }
            }
            if !ai.output.isEmpty || ai.error != nil {
                LFIconButton(systemImage: "trash", tooltip: "清除结果", iconSize: 13) {
                    ai.clearOutput()
                }
            }
        }
    }

    // MARK: - Inline Privacy Confirmation Card

    private var inlineConfirmCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            HStack(spacing: 6) {
                Image(systemName: "paperplane.circle.fill")
                    .foregroundStyle(LFColor.ai)
                Text("发送前确认")
                    .font(LFFont.callout(scale: scale, weight: .semibold))
                    .foregroundStyle(LFColor.textPrimary)
                Spacer()
                Text(provider.title)
                    .font(LFFont.caption(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.ai)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("目标：\(appModel.prefs.aiBaseURL.trimmed.isEmpty ? provider.defaultBaseURL : appModel.prefs.aiBaseURL.trimmed)")
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textTertiary)
                    .lineLimit(1)
                Text("模型：\(ai.activeModelName(from: appModel.prefs))")
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textTertiary)
            }

            let previewText = buildSendPreview()
            Text(previewText)
                .font(LFFont.footnote(scale: scale))
                .foregroundStyle(LFColor.textSecondary)
                .lineLimit(expandConfirmPreview ? nil : 6)
                .padding(LFSpacing.sm)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LFColor.fill)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))

            if previewText.count > 160 {
                Button(expandConfirmPreview ? "收起预览" : "展开完整内容") {
                    expandConfirmPreview.toggle()
                }
                .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
            }

            Toggle(isOn: $ai.skipConfirmationThisSession) {
                Text("本次会话不再询问")
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textSecondary)
            }
            .toggleStyle(.checkbox)

            HStack(spacing: LFSpacing.sm) {
                Button("取消") {
                    withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                        ai.awaitingConfirmation = false
                    }
                }
                .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                Spacer()
                Button("确认发送") {
                    withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                        ai.confirmRun(prefs: appModel.prefs, userStore: appModel.userStore, useCache: !forceRegenerate)
                    }
                }
                .buttonStyle(LFButtonStyle(variant: .primary, size: .small))
            }
        }
        .padding(LFSpacing.md)
        .background(LFColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous)
                .stroke(LFColor.tint(LFColor.ai, .strong), lineWidth: 1.2)
        )
    }

    // MARK: - Output Card

    private var outputCard: some View {
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            HStack(spacing: 6) {
                LFBadge(style: .ai)
                if ai.lastUsedCache {
                    MetaChip(text: "本地缓存", tint: LFColor.textTertiary)
                } else if let ms = ai.lastDurationMs, !ai.isStreaming {
                    let secs = ms >= 1000 ? String(format: "%.1fs", Double(ms) / 1000.0) : "\(ms)ms"
                    MetaChip(text: "\(secs) · \(ai.output.count) 字", tint: LFColor.textTertiary)
                }
                Spacer()
                if !ai.output.isEmpty && !ai.isStreaming {
                    if appModel.selectedVocab != nil {
                        LFIconButton(systemImage: "note.text.badge.plus", tooltip: "追加到当前生词备注", tint: LFColor.ai, iconSize: 13) {
                            Task { await appModel.appendAIOutputToSelectedVocabNote() }
                        }
                    }
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(ai.output, forType: .string)
                        copied = true
                        appModel.showToast("已复制 AI 结果")
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            copied = false
                        }
                    } label: {
                        Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(LFButtonStyle(variant: .ghost, size: .small))
                }
            }

            Group {
                if ai.isStreaming && ai.output.isEmpty {
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        LFSkeletonBlock(width: 180, height: 14)
                        LFSkeletonBlock(height: 14)
                        LFSkeletonBlock(width: 220, height: 14)
                    }
                    .padding(.vertical, LFSpacing.sm)
                } else if ai.output.isEmpty {
                    Text("AI 生成结果会独立展示在这里，不覆盖原文、译文或词典释义。")
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textTertiary)
                        .padding(.vertical, LFSpacing.md)
                } else {
                    renderedMarkdownView(ai.output)
                }
            }

            if !ai.output.isEmpty {
                Divider().overlay(LFColor.borderSubtle)
                Text("AI 生成内容仅供参考，不代表词典释义。")
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textTertiary)
            }
        }
        .padding(LFSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LFColor.tint(LFColor.ai, .subtle).opacity(0.5))
        .background(LFColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LFRadius.lg, style: .continuous)
                .stroke(LFColor.tint(LFColor.ai, .strong), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func renderedMarkdownView(_ raw: String) -> some View {
        let display = ai.isStreaming && cursorVisible ? (raw + " ▍") : raw
        let paragraphs = display.components(separatedBy: "\n\n")
        VStack(alignment: .leading, spacing: LFSpacing.sm) {
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, para in
                let trimmed = para.trimmed
                if !trimmed.isEmpty {
                    if let attributed = try? AttributedString(
                        markdown: trimmed,
                        options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
                    ) {
                        Text(attributed)
                            .font(LFFont.body(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                            .lfBodyLineSpacing()
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    } else {
                        Text(trimmed)
                            .font(LFFont.body(scale: scale))
                            .foregroundStyle(LFColor.textPrimary)
                            .lfBodyLineSpacing()
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Helpers

    private var canPullActiveContext: Bool {
        !appModel.translateInput.trimmed.isEmpty || appModel.selectedVocab != nil || appModel.dictionarySelectedEntry != nil
    }

    private func pullActiveContext() {
        switch appModel.section {
        case .vocabulary:
            if let v = appModel.selectedVocab {
                ai.task = .wordExplanation
                ai.input = v.word
                ai.context = appModel.selectedEntry?.definitionZH ?? ""
                return
            }
        case .dictionary:
            if let e = appModel.dictionarySelectedEntry {
                ai.task = .wordExplanation
                ai.input = e.word
                ai.context = e.definitionZH ?? ""
                return
            }
        default:
            break
        }
        let text = appModel.translateInput.trimmed
        if !text.isEmpty {
            let isWord = PanelViewModel.isWordLike(text)
            ai.task = isWord ? .wordExplanation : .explainContext
            ai.input = text
            ai.context = isWord ? (appModel.translateEntry?.definitionZH ?? "") : appModel.translateOutput
        }
    }

    private func requestGeneration(regenerate: Bool) {
        forceRegenerate = regenerate
        withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
            if provider.isOnDeviceOffline {
                // 内置 0.6B 纯离线推理零数据外发，直接生成无需确认
                ai.requestRun(prefs: appModel.prefs, userStore: appModel.userStore, useCache: !regenerate)
            } else if ai.skipConfirmationThisSession {
                ai.run(prefs: appModel.prefs, userStore: appModel.userStore, useCache: !regenerate)
            } else {
                ai.awaitingConfirmation = true
            }
        }
    }

    private func buildSendPreview() -> String {
        let input = ai.input.trimmed
        let ctx = ai.context.trimmed
        if ctx.isEmpty { return input }
        return "\(input)\n\n上下文：\n\(ctx)"
    }
}
