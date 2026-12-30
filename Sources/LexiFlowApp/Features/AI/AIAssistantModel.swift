import Foundation
import LexiFlowCore

/// 独立隔离的 AI 助手状态模型（Observability 边界）：
/// 流式输出更新仅刷新 AI 检查器视图，不触发 MainWindow / Translate / Vocabulary 整树重绘；
/// 并对流式分片做 33ms（~30fps）合并节流以最小化 Markdown 解析与 CPU 占用。
/// 同时统一调度内置 `llama.cpp` 0.6B Metal 离线引擎与外部 Ollama / OpenAI / Anthropic 服务。
@MainActor
final class AIAssistantModel: ObservableObject {
    @Published var task: AITaskType = .explainContext
    @Published var input = ""
    @Published var context = ""
    @Published var output = ""
    @Published var isStreaming = false
    @Published var error: String?
    @Published var lastUsedCache = false
    @Published var lastDurationMs: Int?
    @Published var awaitingConfirmation = false
    @Published var skipConfirmationThisSession = false
    @Published private(set) var sessionToken = UUID()

    // 配置测试与模型发现（仅设置页观察）
    @Published var testStatus: String?
    @Published var testSucceeded: Bool?
    @Published var isTestingConnection = false
    @Published var keyStored = false
    @Published var keyInput = ""
    @Published var localModels: [String] = []
    @Published var modelDiscoveryStatus: String?
    @Published var isDiscoveringModels = false
    @Published var isEmbeddedModelLoaded = false

    let keychain = KeychainStore(service: "com.lexiflow.app.ai")
    let localModelManager = LocalLLMModelManager()
    let embeddedEngine = EmbeddedLLMEngine(idleTimeoutSeconds: 180)
    private var streamTask: Task<Void, Never>?

    init() {
        keyStored = !((keychain.read() ?? "").trimmed.isEmpty)
    }

    func providerKind(from prefs: AppPreferences) -> AIProviderKind {
        AIProviderKind(rawValue: prefs.aiProvider) ?? .embedded
    }

    func activeModelName(from prefs: AppPreferences) -> String {
        let provider = providerKind(from: prefs)
        if provider == .embedded {
            return localModelManager.activeDisplayName
        }
        let raw = prefs.aiModel.trimmed
        return raw.isEmpty ? provider.defaultModel : raw
    }

    func configSummary(from prefs: AppPreferences) -> String {
        "\(providerKind(from: prefs).title) · \(activeModelName(from: prefs))"
    }

    func isReady(prefs: AppPreferences) -> Bool {
        let provider = providerKind(from: prefs)
        if provider == .embedded {
            return localModelManager.isInstalled
        }
        return !provider.requiresAPIKey || keyStored
    }

    func buildConfig(from prefs: AppPreferences) -> AIConfig? {
        let provider = providerKind(from: prefs)
        if provider == .embedded {
            return AIConfig(
                provider: .embedded,
                baseURL: provider.defaultBaseURL,
                model: localModelManager.activeDisplayName,
                apiKey: ""
            )
        }
        let rawBase = prefs.aiBaseURL.trimmed
        let baseURL = rawBase.isEmpty ? provider.defaultBaseURL : rawBase
        let model = activeModelName(from: prefs)
        let key = (keychain.read() ?? "").trimmed
        if provider.requiresAPIKey && key.isEmpty { return nil }
        return AIConfig(
            provider: provider,
            baseURL: baseURL,
            model: model,
            apiKey: key,
            anthropicVersion: prefs.aiAnthropicVersion
        )
    }

    func prepare(task: AITaskType, input: String, context: String = "") {
        cancel()
        sessionToken = UUID()
        self.task = task
        self.input = input
        self.context = context
        self.output = ""
        self.error = nil
        self.lastUsedCache = false
        self.lastDurationMs = nil
        self.awaitingConfirmation = false
    }

    func clearOutput() {
        cancel()
        output = ""
        error = nil
        lastUsedCache = false
        lastDurationMs = nil
    } // cancel() 已重置 awaitingConfirmation

    func cancel() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
        awaitingConfirmation = false
    }

    /// 统一入口：内置离线模型直接开跑；云端服务需先确认外发内容。
    func requestRun(prefs: AppPreferences, userStore: UserStore?, useCache: Bool = true) {
        let provider = providerKind(from: prefs)
        if provider.isOnDeviceOffline || skipConfirmationThisSession {
            run(prefs: prefs, userStore: userStore, useCache: useCache)
        } else {
            awaitingConfirmation = true
        }
    }

    func confirmRun(prefs: AppPreferences, userStore: UserStore?, useCache: Bool = true) {
        awaitingConfirmation = false
        run(prefs: prefs, userStore: userStore, useCache: useCache)
    }

    /// 基于当前结果进行简短追问：把上一轮结果作为上下文，不覆盖旧内容直到新生成开始。
    func askFollowUp(_ question: String, prefs: AppPreferences, userStore: UserStore?) {
        let q = question.trimmed
        guard !q.isEmpty else { return }
        streamTask?.cancel()
        task = .followUp
        input = q
        context = output.trimmed
        error = nil
        lastUsedCache = false
        lastDurationMs = nil
        awaitingConfirmation = false
        requestRun(prefs: prefs, userStore: userStore, useCache: true)
    }

    func unloadEmbeddedModel(notify: ((String) -> Void)? = nil) async {
        cancel()
        await embeddedEngine.unload()
        isEmbeddedModelLoaded = false
        notify?("已释放内置 0.6B 模型内存")
    }

    // MARK: - Keychain

    func saveKey(notify: (String) -> Void) {
        let value = keyInput.trimmed
        guard !value.isEmpty else {
            notify("请输入 API Key")
            return
        }
        let ok = keychain.save(value)
        keyStored = ok && !(keychain.read() ?? "").trimmed.isEmpty
        if ok {
            keyInput = ""
            notify("API Key 已保存到本机钥匙串")
        } else {
            notify("保存 API Key 失败")
        }
    }

    func clearKey(notify: (String) -> Void) {
        _ = keychain.delete()
        keyInput = ""
        keyStored = false
        testStatus = nil
        testSucceeded = nil
        notify("已清除本机保存的 API Key")
    }

    // MARK: - Connection / Local Inference Test & Ollama Discovery

    func testConnection(prefs: AppPreferences, notify: (String) -> Void) async {
        let provider = providerKind(from: prefs)

        if provider == .embedded {
            guard let modelURL = localModelManager.installedModelURL else {
                testSucceeded = false
                testStatus = LocalLLMError.modelNotInstalled.localizedDescription
                return
            }
            isTestingConnection = true
            testSucceeded = nil
            testStatus = "正在加载模型并测试 Metal 推理…"
            defer { isTestingConnection = false }

            do {
                let res = try await embeddedEngine.ping(modelURL: modelURL)
                isEmbeddedModelLoaded = await embeddedEngine.isLoaded
                testSucceeded = true
                testStatus = "本地推理正常（\(res.latencyMs) ms · Metal）：\(String(res.reply.prefix(48)))"
                notify("内置 0.6B 推理测试通过（\(res.latencyMs) ms）")
            } catch {
                testSucceeded = false
                testStatus = "本地推理失败：\(error.localizedDescription)"
                notify("内置 0.6B 推理测试失败")
            }
            return
        }

        if !keyInput.trimmed.isEmpty {
            saveKey(notify: notify)
        }
        guard let config = buildConfig(from: prefs) else {
            testSucceeded = false
            testStatus = "请先保存有效的 API Key（Ollama 可不填）"
            return
        }
        isTestingConnection = true
        testSucceeded = nil
        testStatus = "正在测试连接…"
        defer { isTestingConnection = false }

        do {
            let res = try await AIClient(config: config).ping()
            testSucceeded = true
            testStatus = "连接成功（\(res.latencyMs) ms）：\(String(res.reply.prefix(48)))"
            notify("AI 连接测试成功（\(res.latencyMs) ms）")
        } catch {
            testSucceeded = false
            testStatus = "连接失败：\(AIError.friendlyMessage(for: error, provider: provider))"
            notify("AI 连接测试失败")
        }
    }

    func discoverLocalModels(prefs: AppPreferences, onSelectDefault: (String) -> Void) async {
        let baseURL = prefs.aiBaseURL.trimmed.isEmpty ? AIProviderKind.ollama.defaultBaseURL : prefs.aiBaseURL.trimmed
        let key = (keychain.read() ?? "").trimmed
        let config = AIConfig(provider: .ollama, baseURL: baseURL, model: prefs.aiModel, apiKey: key)
        isDiscoveringModels = true
        modelDiscoveryStatus = "正在发现本地模型…"
        defer { isDiscoveringModels = false }

        do {
            let models = try await AIClient(config: config).listLocalModels()
            let names = models.map(\.name)
            localModels = names
            if names.isEmpty {
                modelDiscoveryStatus = "未发现本地模型，请先执行 ollama pull <模型名>"
            } else {
                modelDiscoveryStatus = "已发现 \(names.count) 个本地模型"
                if !names.contains(prefs.aiModel) {
                    onSelectDefault(names[0])
                }
            }
        } catch {
            localModels = []
            modelDiscoveryStatus = "发现失败：\(AIError.friendlyMessage(for: error, provider: .ollama))"
        }
    }

    // MARK: - Streaming Run with 30fps Coalescing

    func run(prefs: AppPreferences, userStore: UserStore?, useCache: Bool = true) {
        streamTask?.cancel()
        error = nil
        awaitingConfirmation = false
        lastDurationMs = nil

        let provider = providerKind(from: prefs)
        let embeddedModelURL: URL?
        if provider == .embedded {
            guard let url = localModelManager.installedModelURL else {
                error = LocalLLMError.modelNotInstalled.localizedDescription
                return
            }
            embeddedModelURL = url
        } else {
            embeddedModelURL = nil
        }

        guard let config = buildConfig(from: prefs) else {
            error = "尚未配置 API Key，请先在设置 → AI 助手中保存密钥。"
            return
        }
        let trimmedInput = input.trimmed
        guard !trimmedInput.isEmpty else {
            error = "请输入要处理的内容。"
            return
        }

        let trimmedContext = context.trimmed
        let activeTask = task
        let cacheKey = AIClient.cacheKey(
            task: activeTask,
            provider: config.provider,
            baseURL: config.baseURL,
            model: config.model,
            input: trimmedInput,
            context: trimmedContext
        )
        let sourceHash = AIClient.sourceHash(task: activeTask, input: trimmedInput, context: trimmedContext)

        output = ""
        lastUsedCache = false
        isStreaming = true
        let started = Date()

        streamTask = Task { [weak self] in
            guard let self else { return }
            if useCache, let store = userStore,
               let cached = try? await store.aiCachedResult(cacheKey: cacheKey),
               !cached.trimmed.isEmpty {
                self.output = cached
                self.lastUsedCache = true
                self.lastDurationMs = max(1, Int(Date().timeIntervalSince(started) * 1000))
                self.isStreaming = false
                return
            }

            let stream: AsyncThrowingStream<String, Error>
            if let modelURL = embeddedModelURL {
                let sysPrompt = activeTask.systemPrompt + "\n请直接输出最终 Markdown 结果，不要复述提示词或上文，总字数不超过 260 字。"
                let userPrompt = activeTask.userMessage(input: trimmedInput, context: trimmedContext)
                stream = await self.embeddedEngine.stream(
                    modelURL: modelURL,
                    system: sysPrompt,
                    user: userPrompt,
                    maxTokens: 512,
                    greedy: false
                )
            } else {
                stream = AIClient(config: config).stream(task: activeTask, input: trimmedInput, context: trimmedContext)
            }

            var accumulated = ""
            var lastFlush = Date.distantPast
            let flushInterval: TimeInterval = 0.033 // ~30fps UI coalescing

            do {
                for try await chunk in stream {
                    if Task.isCancelled { break }
                    accumulated += chunk
                    let now = Date()
                    if now.timeIntervalSince(lastFlush) >= flushInterval {
                        self.output = accumulated
                        lastFlush = now
                    }
                }
                if provider == .embedded {
                    self.isEmbeddedModelLoaded = await self.embeddedEngine.isLoaded
                }
                if Task.isCancelled {
                    self.output = accumulated
                    self.isStreaming = false
                    return
                }
                let finalResult = accumulated.trimmed
                if finalResult.isEmpty { throw AIError.emptyResponse }
                self.output = finalResult
                self.lastDurationMs = max(1, Int(Date().timeIntervalSince(started) * 1000))
                if let store = userStore {
                    _ = try? await store.saveAIResult(
                        cacheKey: cacheKey,
                        taskType: activeTask.rawValue,
                        model: config.model,
                        sourceHash: sourceHash,
                        resultMarkdown: finalResult
                    )
                }
                self.isStreaming = false
            } catch {
                if Task.isCancelled {
                    self.isStreaming = false
                    return
                }
                self.error = provider == .embedded
                    ? error.localizedDescription
                    : AIError.friendlyMessage(for: error, provider: provider)
                self.isStreaming = false
            }
        }
    }
}
