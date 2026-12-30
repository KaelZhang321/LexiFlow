import Foundation
import LexiFlowCore

@MainActor
extension AppModel {
    var aiProviderKind: AIProviderKind {
        AIProviderKind(rawValue: prefs.aiProvider) ?? .openAICompatible
    }

    var aiConfigSummary: String {
        "\(aiProviderKind.title) · \(prefs.aiModel.trimmed.isEmpty ? aiProviderKind.defaultModel : prefs.aiModel.trimmed)"
    }

    /// 仅根据当前偏好与钥匙串构造配置；不写入偏好或日志。
    func currentAIConfig() -> AIConfig? {
        let provider = aiProviderKind
        let rawBase = prefs.aiBaseURL.trimmed
        let baseURL = rawBase.isEmpty ? provider.defaultBaseURL : rawBase
        let rawModel = prefs.aiModel.trimmed
        let model = rawModel.isEmpty ? provider.defaultModel : rawModel
        let key = (aiKeychain.read() ?? "").trimmed
        if provider.requiresAPIKey && key.isEmpty { return nil }
        return AIConfig(provider: provider,
                        baseURL: baseURL,
                        model: model,
                        apiKey: key,
                        anthropicVersion: prefs.aiAnthropicVersion)
    }

    func setAIProvider(_ provider: AIProviderKind) {
        updatePrefs {
            $0.aiProvider = provider.rawValue
            $0.aiBaseURL = provider.defaultBaseURL
            $0.aiModel = provider.defaultModel
        }
        aiTestStatus = nil
        aiModelDiscoveryStatus = nil
        if provider == .ollama {
            Task { await discoverLocalModels() }
        } else {
            aiLocalModels = []
        }
    }

    /// 面向本地 Ollama 服务发现已安装模型，并刷新模型下拉列表。
    func discoverLocalModels() async {
        let baseURL = prefs.aiBaseURL.trimmed.isEmpty
            ? AIProviderKind.ollama.defaultBaseURL
            : prefs.aiBaseURL.trimmed
        let key = (aiKeychain.read() ?? "").trimmed
        let config = AIConfig(provider: .ollama, baseURL: baseURL,
                              model: prefs.aiModel, apiKey: key)
        aiModelDiscoveryStatus = "正在发现本地模型…"
        do {
            let models = try await AIClient(config: config).listLocalModels()
            let names = models.map(\.name)
            aiLocalModels = names
            if names.isEmpty {
                aiModelDiscoveryStatus = "未发现本地模型，请先执行 ollama pull <模型名>"
            } else {
                aiModelDiscoveryStatus = "已发现 \(names.count) 个本地模型"
                if !names.contains(prefs.aiModel) {
                    updatePrefs { $0.aiModel = names[0] }
                }
            }
        } catch {
            aiLocalModels = []
            aiModelDiscoveryStatus = "发现失败：\(error.localizedDescription)"
        }
    }

    func saveAIKey() {
        let value = aiKeyInput.trimmed
        guard !value.isEmpty else {
            showToast("请输入 API Key")
            return
        }
        let ok = aiKeychain.save(value)
        aiKeyStored = ok && !(aiKeychain.read() ?? "").trimmed.isEmpty
        if ok {
            aiKeyInput = ""
            showToast("API Key 已保存到本机钥匙串")
        } else {
            showToast("保存 API Key 失败")
        }
    }

    func clearAIKey() {
        _ = aiKeychain.delete()
        aiKeyInput = ""
        aiKeyStored = false
        aiTestStatus = nil
        showToast("已清除本机保存的 API Key")
    }

    func testAIConnection() async {
        if !aiKeyInput.trimmed.isEmpty {
            saveAIKey()
        }
        guard let config = currentAIConfig() else {
            aiTestStatus = "请先保存有效的 API Key（Ollama 可不填）"
            return
        }
        aiTestStatus = "正在测试连接…"
        do {
            let reply = try await AIClient(config: config).ping()
            aiTestStatus = "连接成功：\(String(reply.prefix(60)))"
            showToast("AI 连接测试成功")
        } catch {
            aiTestStatus = "连接失败：\(error.localizedDescription)"
            showToast("AI 连接测试失败")
        }
    }

    func presentAIAssistant(task: AITaskType, input: String, context: String = "") {
        aiTask = task
        aiInput = input
        aiContext = context
        aiOutput = ""
        aiError = nil
        aiLastUsedCache = false
        showAIAssistant = true
    }

    func cancelAI() {
        aiTaskHandle?.cancel()
        aiTaskHandle = nil
        aiIsStreaming = false
    }

    /// 需要用户在界面中确认后调用；结果明确标注为 AI 生成，不覆盖原文或译文。
    func runAIAssistant(useCache: Bool = true) {
        aiTaskHandle?.cancel()
        aiError = nil
        guard prefs.aiEnabled else {
            aiError = "AI 助手未启用，请先在 设置 → AI 助手 中开启并配置。"
            return
        }
        guard let config = currentAIConfig() else {
            aiError = "尚未配置 API Key，请先在 设置 → AI 助手 中保存密钥。"
            return
        }
        let input = aiInput.trimmed
        guard !input.isEmpty else {
            aiError = "请输入要处理的内容。"
            return
        }
        let context = aiContext.trimmed
        let task = aiTask
        let cacheKey = AIClient.cacheKey(task: task, provider: config.provider,
                                        baseURL: config.baseURL, model: config.model,
                                        input: input, context: context)
        let sourceHash = AIClient.sourceHash(task: task, input: input, context: context)
        aiOutput = ""
        aiLastUsedCache = false
        aiIsStreaming = true

        aiTaskHandle = Task { [weak self] in
            guard let self else { return }
            if useCache, let store = self.userStore,
               let cached = try? await store.aiCachedResult(cacheKey: cacheKey),
               !cached.trimmed.isEmpty {
                self.aiOutput = cached
                self.aiLastUsedCache = true
                self.aiIsStreaming = false
                return
            }
            let client = AIClient(config: config)
            var accumulated = ""
            do {
                for try await chunk in client.stream(task: task, input: input, context: context) {
                    if Task.isCancelled { break }
                    accumulated += chunk
                    self.aiOutput = accumulated
                }
                if Task.isCancelled {
                    self.aiIsStreaming = false
                    return
                }
                let result = accumulated.trimmed
                if result.isEmpty { throw AIError.emptyResponse }
                if let store = self.userStore {
                    _ = try? await store.saveAIResult(cacheKey: cacheKey,
                                                      taskType: task.rawValue,
                                                      model: config.model,
                                                      sourceHash: sourceHash,
                                                      resultMarkdown: result)
                }
                self.aiIsStreaming = false
            } catch {
                if Task.isCancelled {
                    self.aiIsStreaming = false
                    return
                }
                self.aiError = error.localizedDescription
                self.aiIsStreaming = false
            }
        }
    }
}
