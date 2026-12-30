import SwiftUI
import AppKit
import LexiFlowCore

/// AI 助手侧边检查器（宽屏并排对照，窄屏回落为 Sheet）。
/// 独立于词典与译文，以专属紫色（#7C4DEB）视觉隔离，发送前提供内联确认卡。
struct AIAssistantView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.lfFontScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var isSheetFallback: Bool = false

    @State private var showInlineConfirm = false
    @State private var skipConfirmThisSession = false
    @State private var showContextEditor = false
    @State private var expandConfirmPreview = false
    @State private var forceRegenerate = false
    @State private var copied = false
    @State private var cursorVisible = true

    private var isConfigured: Bool {
        appModel.prefs.aiEnabled && (!appModel.aiProviderKind.requiresAPIKey || appModel.aiKeyStored)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 2pt AI 专属顶线
            Rectangle()
                .fill(LFColor.ai)
                .frame(height: 2)

            header
                .padding(.horizontal, LFSpacing.lg)
                .padding(.vertical, LFSpacing.md)

            Divider().overlay(LFColor.borderSubtle)

            if !isConfigured {
                unconfiguredState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: LFSpacing.md) {
                        taskRow
                        inputEditor
                        contextSection
                        actionRow
                        if showInlineConfirm {
                            inlineConfirmCard
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        if let error = appModel.aiError, !error.isEmpty {
                            LFInlineError(message: error, actionTitle: "重试") {
                                requestGeneration(regenerate: forceRegenerate)
                            }
                        }
                        outputCard
                    }
                    .padding(LFSpacing.lg)
                }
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
            showContextEditor = !appModel.aiContext.trimmed.isEmpty
        }
        .onChange(of: appModel.aiContext) { _, newValue in
            if !newValue.trimmed.isEmpty { showContextEditor = true }
        }
        .task(id: appModel.aiIsStreaming) {
            guard appModel.aiIsStreaming, !reduceMotion else {
                cursorVisible = false
                return
            }
            cursorVisible = true
            while appModel.aiIsStreaming && !Task.isCancelled {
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
            LFBadge(style: .custom(text: "BYOK", color: LFColor.ai))
            Spacer()
            LFIconButton(systemImage: "gearshape", tooltip: "打开 AI 设置", iconSize: 13) {
                if isSheetFallback { appModel.showAIAssistant = false }
                appModel.openSettings(category: .ai)
            }
            LFIconButton(systemImage: "xmark", tooltip: "关闭 AI 助手", iconSize: 12) {
                appModel.cancelAI()
                appModel.showAIAssistant = false
            }
        }
    }

    // MARK: - Unconfigured Empty State

    private var unconfiguredState: some View {
        VStack(alignment: .leading, spacing: LFSpacing.lg) {
            Spacer(minLength: LFSpacing.lg)
            VStack(spacing: LFSpacing.md) {
                ZStack {
                    Circle()
                        .fill(LFColor.aiSoft)
                        .frame(width: 56, height: 56)
                    Image(systemName: "sparkles")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(LFColor.ai)
                }
                Text("配置你自己的 AI 服务")
                    .font(LFFont.title3(scale: scale))
                    .foregroundStyle(LFColor.textPrimary)
                Text("AI 助手默认关闭。配置你自己的 API Key 或本地 Ollama 后，即可在此并排查看词源讲解、语境分析与造句。")
                    .font(LFFont.footnote(scale: scale))
                    .foregroundStyle(LFColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .lfBodyLineSpacing()
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: LFSpacing.sm) {
                providerMiniCard(title: "OpenAI 兼容", subtitle: "GPT-4o / DeepSeek / 兼容端点", icon: "cloud")
                providerMiniCard(title: "Anthropic Claude", subtitle: "Claude 3.5 / 4 系列模型", icon: "sparkles.rectangle.stack")
                providerMiniCard(title: "Ollama 本地模型", subtitle: "完全离线 · 无需 API Key", icon: "desktopcomputer")
            }

            Button {
                if isSheetFallback { appModel.showAIAssistant = false }
                appModel.openSettings(category: .ai)
            } label: {
                Label("打开 AI 设置", systemImage: "gearshape")
            }
            .buttonStyle(LFButtonStyle(variant: .primary, size: .regular, fullWidth: true))

            Spacer(minLength: LFSpacing.huge)
        }
        .padding(LFSpacing.xl)
    }

    private func providerMiniCard(title: String, subtitle: String, icon: String) -> some View {
        HStack(spacing: LFSpacing.md) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(LFColor.ai)
                .frame(width: 28, height: 28)
                .background(LFColor.aiSoft)
                .clipShape(RoundedRectangle(cornerRadius: LFRadius.sm, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(LFFont.callout(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.textPrimary)
                Text(subtitle)
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textTertiary)
            }
            Spacer()
        }
        .padding(LFSpacing.md)
        .background(LFColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LFRadius.md, style: .continuous)
                .stroke(LFColor.borderSubtle, lineWidth: 1)
        )
    }

    // MARK: - Controls

    private var taskRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: LFSpacing.sm) {
                Picker("AI 任务", selection: $appModel.aiTask) {
                    ForEach(AITaskType.allCases) { task in
                        Label(task.title, systemImage: task.systemImage).tag(task)
                    }
                }
                .labelsHidden()
                Spacer(minLength: 4)
                Text(appModel.prefs.aiModel.trimmed.isEmpty ? appModel.aiProviderKind.defaultModel : appModel.prefs.aiModel.trimmed)
                    .font(LFFont.caption(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.textTertiary)
                    .lineLimit(1)
            }
        }
    }

    private var inputEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            LFOverline(title: "输入")
            ZStack(alignment: .topLeading) {
                if appModel.aiInput.isEmpty {
                    Text(appModel.aiTask.inputPlaceholder)
                        .font(LFFont.callout(scale: scale))
                        .foregroundStyle(LFColor.textDisabled)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $appModel.aiInput)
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
                TextEditor(text: $appModel.aiContext)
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
            if appModel.aiIsStreaming {
                Button {
                    appModel.cancelAI()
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
                .disabled(appModel.aiInput.trimmed.isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
            }

            if !appModel.aiIsStreaming && !appModel.aiOutput.isEmpty {
                LFIconButton(systemImage: "arrow.clockwise", tooltip: "跳过缓存重新生成", iconSize: 13) {
                    requestGeneration(regenerate: true)
                }
            }
            if !appModel.aiOutput.isEmpty || appModel.aiError != nil {
                LFIconButton(systemImage: "trash", tooltip: "清除结果", iconSize: 13) {
                    appModel.cancelAI()
                    appModel.aiOutput = ""
                    appModel.aiError = nil
                    appModel.aiLastUsedCache = false
                    showInlineConfirm = false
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
                Text(appModel.aiProviderKind.title)
                    .font(LFFont.caption(scale: scale, weight: .medium))
                    .foregroundStyle(LFColor.ai)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("目标：\(appModel.prefs.aiBaseURL.trimmed.isEmpty ? appModel.aiProviderKind.defaultBaseURL : appModel.prefs.aiBaseURL.trimmed)")
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textTertiary)
                    .lineLimit(1)
                Text("模型：\(appModel.prefs.aiModel.trimmed.isEmpty ? appModel.aiProviderKind.defaultModel : appModel.prefs.aiModel.trimmed)")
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

            Toggle(isOn: $skipConfirmThisSession) {
                Text("本次会话不再询问")
                    .font(LFFont.caption(scale: scale, weight: .regular))
                    .foregroundStyle(LFColor.textSecondary)
            }
            .toggleStyle(.checkbox)

            HStack(spacing: LFSpacing.sm) {
                Button("取消") {
                    withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                        showInlineConfirm = false
                    }
                }
                .buttonStyle(LFButtonStyle(variant: .secondary, size: .small))
                Spacer()
                Button("确认发送") {
                    withAnimation(LFMotion.resolve(LFMotion.fast, reduceMotion: reduceMotion)) {
                        showInlineConfirm = false
                    }
                    appModel.runAIAssistant(useCache: !forceRegenerate)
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
            HStack(spacing: LFSpacing.sm) {
                LFBadge(style: .ai)
                if appModel.aiLastUsedCache {
                    MetaChip(text: "本地缓存", tint: LFColor.textTertiary)
                }
                Spacer()
                if !appModel.aiOutput.isEmpty {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(appModel.aiOutput, forType: .string)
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
                if appModel.aiIsStreaming && appModel.aiOutput.isEmpty {
                    VStack(alignment: .leading, spacing: LFSpacing.sm) {
                        LFSkeletonBlock(width: 180, height: 14)
                        LFSkeletonBlock(height: 14)
                        LFSkeletonBlock(width: 220, height: 14)
                    }
                    .padding(.vertical, LFSpacing.sm)
                } else if appModel.aiOutput.isEmpty {
                    Text("AI 生成结果会独立展示在这里，不覆盖原文、译文或词典释义。")
                        .font(LFFont.footnote(scale: scale))
                        .foregroundStyle(LFColor.textTertiary)
                        .padding(.vertical, LFSpacing.md)
                } else {
                    renderedMarkdownView(appModel.aiOutput)
                }
            }

            if !appModel.aiOutput.isEmpty {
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
        let display = appModel.aiIsStreaming && cursorVisible ? (raw + " ▍") : raw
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

    private func requestGeneration(regenerate: Bool) {
        forceRegenerate = regenerate
        if skipConfirmThisSession {
            appModel.runAIAssistant(useCache: !regenerate)
        } else {
            withAnimation(LFMotion.resolve(LFMotion.base, reduceMotion: reduceMotion)) {
                showInlineConfirm = true
            }
        }
    }

    private func buildSendPreview() -> String {
        let input = appModel.aiInput.trimmed
        let ctx = appModel.aiContext.trimmed
        if ctx.isEmpty { return input }
        return "\(input)\n\n上下文：\n\(ctx)"
    }
}
