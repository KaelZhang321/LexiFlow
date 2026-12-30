import SwiftUI
import LexiFlowCore

struct AIAssistantView: View {
    @EnvironmentObject var appModel: AppModel
    @State private var showConfirm = false
    @State private var copied = false
    @State private var forceRegenerate = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if !appModel.prefs.aiEnabled || (appModel.aiProviderKind.requiresAPIKey && !appModel.aiKeyStored) {
                configBanner
            }
            taskRow
            inputEditor
            contextEditor
            actionRow
            if let error = appModel.aiError, !error.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.warning)
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.warning.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            outputCard
        }
        .padding(22)
        .frame(minWidth: 720, idealWidth: 780, minHeight: 640, idealHeight: 700)
        .background(Theme.windowBackground)
        .alert("确认发送到外部 AI 服务？", isPresented: $showConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认发送") {
                appModel.runAIAssistant(useCache: !forceRegenerate)
            }
        } message: {
            Text(confirmMessage)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(Theme.accent)
                    Text("AI 助手")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    MetaChip(text: "AI 生成", tint: Theme.accent)
                    MetaChip(text: "BYOK", tint: Theme.textSecondary)
                }
                Text("独立候选内容，不覆盖原文与译文；发送前需确认，结果仅供学习参考，不代表词典释义。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Button {
                appModel.cancelAI()
                appModel.showAIAssistant = false
            } label: {
                Text("关闭")
            }
            .buttonStyle(GhostButtonStyle())
        }
    }

    private var configBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.fill")
                .foregroundStyle(Theme.warning)
            Text(appModel.prefs.aiEnabled
                 ? "尚未保存 API Key；请先在设置中完成 AI 配置。"
                 : "AI 助手尚未启用，请先在设置中开启并配置提供商与模型。")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            Button("打开 AI 设置") {
                appModel.showAIAssistant = false
                Task {
                    try? await Task.sleep(for: .milliseconds(220))
                    appModel.showSettings = true
                }
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(10)
        .background(Theme.warning.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var taskRow: some View {
        HStack(spacing: 10) {
            Text("任务")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            Picker("AI 任务", selection: $appModel.aiTask) {
                ForEach(AITaskType.allCases) { task in
                    Label(task.title, systemImage: task.systemImage).tag(task)
                }
            }
            .labelsHidden()
            .frame(width: 220)
            Spacer()
            Text(appModel.aiConfigSummary)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
        }
    }

    private var inputEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("输入")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            ZStack(alignment: .topLeading) {
                if appModel.aiInput.isEmpty {
                    Text(appModel.aiTask.inputPlaceholder)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $appModel.aiInput)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .frame(minHeight: 92, maxHeight: 120)
            }
            .background(Theme.fill)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
        }
    }

    private var contextEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("上下文 / 参考内容（可选）")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            TextEditor(text: $appModel.aiContext)
                .font(.system(size: 12.5))
                .scrollContentBackground(.hidden)
                .padding(4)
                .frame(minHeight: 62, maxHeight: 88)
                .background(Theme.fill)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
        }
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button {
                forceRegenerate = false
                showConfirm = true
            } label: {
                Label(appModel.aiIsStreaming ? "生成中…" : "生成", systemImage: "sparkles")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(appModel.aiIsStreaming || appModel.aiInput.trimmed.isEmpty)

            if appModel.aiIsStreaming {
                Button("停止") {
                    appModel.cancelAI()
                }
                .buttonStyle(SecondaryButtonStyle())
            } else if !appModel.aiOutput.isEmpty {
                Button {
                    forceRegenerate = true
                    showConfirm = true
                } label: {
                    Label("重新生成", systemImage: "arrow.clockwise")
                }
                .buttonStyle(SecondaryButtonStyle())
            }

            if !appModel.aiOutput.isEmpty || appModel.aiError != nil {
                Button("清除") {
                    appModel.cancelAI()
                    appModel.aiOutput = ""
                    appModel.aiError = nil
                    appModel.aiLastUsedCache = false
                }
                .buttonStyle(GhostButtonStyle())
            }
            Spacer()
            Text("请求前会再次确认发送内容")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private var outputCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.accent)
                Text("AI 生成内容")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("仅供参考，不代表词典释义")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                if appModel.aiLastUsedCache {
                    MetaChip(text: "本地缓存", tint: Theme.textSecondary)
                }
                Spacer()
                if !appModel.aiOutput.isEmpty {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(appModel.aiOutput, forType: .string)
                        copied = true
                        appModel.showToast("已复制 AI 结果")
                        Task {
                            try? await Task.sleep(for: .seconds(1.6))
                            copied = false
                        }
                    } label: {
                        Label(copied ? "已复制" : "复制结果", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(GhostButtonStyle())
                }
            }
            ScrollView {
                if appModel.aiIsStreaming && appModel.aiOutput.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在等待 AI 响应…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.vertical, 10)
                } else if appModel.aiOutput.isEmpty {
                    Text("生成的解释会显示在这里，并明确标注为 AI 生成。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.vertical, 10)
                } else {
                    Text(appModel.aiOutput)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textPrimary)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 180, maxHeight: .infinity, alignment: .topLeading)
            .padding(12)
            .background(Theme.content)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.separator, lineWidth: 0.8))
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cardBackground(padding: 0)
    }

    private var confirmMessage: String {
        let input = appModel.aiInput.trimmed
        let context = appModel.aiContext.trimmed
        var preview = input.count > 300 ? String(input.prefix(300)) + "…" : input
        if !context.isEmpty {
            let ctx = context.count > 200 ? String(context.prefix(200)) + "…" : context
            preview += "\n\n上下文：\n\(ctx)"
        }
        return "将把以下内容发送至 \(appModel.aiProviderKind.title)（\(appModel.prefs.aiBaseURL.isEmpty ? appModel.aiProviderKind.defaultBaseURL : appModel.prefs.aiBaseURL)，模型 \(appModel.prefs.aiModel)）：\n\n\(preview)\n\nAI 结果仅作参考并会标注为 AI 生成。"
    }
}
