import Foundation
import Combine
import LexiFlowCore

/// 今日页「AI 学习总结」独立状态模型：
/// 仅在今日页内部刷新，不干扰右侧 AI 检查器；内置 0.6B 离线自动生成，云端引擎由用户点击触发。
@MainActor
final class TodayAISummaryModel: ObservableObject {
    @Published var summary = ""
    @Published var isGenerating = false
    @Published var error: String?
    @Published var lastUpdated: Date?
    @Published var usedCache = false

    private var streamTask: Task<Void, Never>?
    private var lastFingerprint: String?

    /// 页面出现或数据变化时调用：本地离线引擎自动生成/命中缓存；云端引擎不自动外发。
    func generateIfNeeded(appModel: AppModel) {
        guard appModel.isReady else { return }
        guard checkReadiness(appModel) else { return }
        let provider = appModel.ai.providerKind(from: appModel.prefs)
        guard provider.isOnDeviceOffline else { return }
        let payload = makePayload(appModel)
        guard payload.fingerprint != lastFingerprint || summary.isEmpty else { return }
        launch(appModel: appModel, payload: payload, force: false)
    }

    /// 用户点击「重新生成」：跳过缓存强制生成（云端服务同样在此显式点击后发送）。
    func regenerate(appModel: AppModel) {
        guard appModel.isReady else { return }
        guard checkReadiness(appModel) else { return }
        launch(appModel: appModel, payload: makePayload(appModel), force: true)
    }

    private func makePayload(_ appModel: AppModel) -> LearningSummaryPayload {
        LearningSummaryPayload.build(
            stats: appModel.stats,
            dailyPoints: appModel.dailyPoints,
            extendedStats: appModel.extendedStats
        )
    }

    private func checkReadiness(_ appModel: AppModel) -> Bool {
        let provider = appModel.ai.providerKind(from: appModel.prefs)
        guard appModel.ai.isReady(prefs: appModel.prefs) else {
            error = provider == .embedded
                ? "内置 0.6B 模型尚未下载，请前往设置 → AI 助手下载。"
                : "尚未在设置中配置 API Key，请前往设置 → AI 助手填写。"
            isGenerating = false
            return false
        }
        if error != nil && summary.isEmpty { error = nil }
        return true
    }

    private func launch(appModel: AppModel, payload: LearningSummaryPayload, force: Bool) {
        streamTask?.cancel()
        lastFingerprint = payload.fingerprint
        error = nil
        usedCache = false

        let prefs = appModel.prefs
        let provider = appModel.ai.providerKind(from: prefs)
        let task = AITaskType.learningSummary
        let modelName = appModel.ai.activeModelName(from: prefs)
        let baseURL = provider == .embedded
            ? provider.defaultBaseURL
            : (prefs.aiBaseURL.trimmed.isEmpty ? provider.defaultBaseURL : prefs.aiBaseURL.trimmed)
        let cacheKey = AIClient.cacheKey(
            task: task,
            provider: provider,
            baseURL: baseURL,
            model: modelName,
            input: payload.data,
            context: ""
        )
        let sourceHash = AIClient.sourceHash(task: task, input: payload.data, context: "")
        let store = appModel.userStore
        let config = appModel.ai.buildConfig(from: prefs)
        let embeddedURL = appModel.ai.localModelManager.installedModelURL
        let embeddedEngine = appModel.ai.embeddedEngine

        streamTask = Task { [weak self] in
            guard let self else { return }
            if !force, let store,
               let cached = try? await store.aiCachedResult(cacheKey: cacheKey),
               !cached.trimmed.isEmpty {
                self.summary = cached
                self.usedCache = true
                self.lastUpdated = Date()
                self.isGenerating = false
                return
            }

            self.summary = ""
            self.isGenerating = true
            do {
                let stream: AsyncThrowingStream<String, Error>
                if provider.isOnDeviceOffline {
                    guard let url = embeddedURL else { throw AIError.serverError("内置 0.6B 模型尚未下载") }
                    let system = task.systemPrompt + "\n输出要求：一段自然中文正文，禁止标题、列表、加粗和表情，180 字以内。"
                    let user = task.userMessage(input: payload.data, context: "")
                    stream = await embeddedEngine.stream(
                        modelURL: url,
                        system: system,
                        user: user,
                        maxTokens: 300,
                        greedy: false
                    )
                } else {
                    guard let config else { throw AIError.missingAPIKey }
                    stream = AIClient(config: config).stream(task: task, input: payload.data, context: "")
                }

                var accumulated = ""
                var lastFlush = Date.distantPast
                for try await chunk in stream {
                    if Task.isCancelled { break }
                    accumulated += chunk
                    let now = Date()
                    if now.timeIntervalSince(lastFlush) >= 0.05 {
                        self.summary = accumulated
                        lastFlush = now
                    }
                }
                if Task.isCancelled {
                    self.isGenerating = false
                    return
                }
                let finalText = accumulated.trimmed
                if finalText.isEmpty { throw AIError.emptyResponse }
                self.summary = finalText
                self.lastUpdated = Date()
                self.usedCache = false
                self.isGenerating = false
                if let store {
                    _ = try? await store.saveAIResult(
                        cacheKey: cacheKey,
                        taskType: task.rawValue,
                        model: modelName,
                        sourceHash: sourceHash,
                        resultMarkdown: finalText
                    )
                }
            } catch {
                if Task.isCancelled {
                    self.isGenerating = false
                    return
                }
                self.error = provider.isOnDeviceOffline
                    ? error.localizedDescription
                    : AIError.friendlyMessage(for: error, provider: provider)
                self.isGenerating = false
            }
        }
    }
}
