import Foundation
import CryptoKit

/// AI 提供商（支持内置 0.6B 离线小模型、Ollama 本地服务及 OpenAI/Anthropic BYOK）。
public enum AIProviderKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case embedded = "embedded"
    case ollama = "ollama"
    case openAICompatible = "openai"
    case anthropic = "anthropic"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .embedded: return "内置 0.6B"
        case .ollama: return "Ollama（本地）"
        case .openAICompatible: return "OpenAI 兼容"
        case .anthropic: return "Anthropic"
        }
    }

    public var subtitle: String {
        switch self {
        case .embedded: return "llama.cpp 离线 · ~397MB"
        case .ollama: return "本地服务 · 免 Key"
        case .openAICompatible: return "需 API Key"
        case .anthropic: return "需 API Key"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .embedded: return "local://llama.cpp"
        case .ollama: return "http://localhost:11434"
        case .openAICompatible: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com"
        }
    }

    public var defaultModel: String {
        switch self {
        case .embedded: return LocalLLMModelSpec.qwen3_0_6B.displayName
        case .ollama: return "llama3.2"
        case .openAICompatible: return "gpt-4o-mini"
        case .anthropic: return "claude-3-5-haiku-latest"
        }
    }

    public var requiresAPIKey: Bool {
        self == .openAICompatible || self == .anthropic
    }

    public var isOnDeviceOffline: Bool {
        self == .embedded
    }
}

/// AI 增强任务类型（模板）。所有结果均标注为 AI 生成，不冒充词典释义。
public enum AITaskType: String, CaseIterable, Codable, Sendable, Identifiable {
    case wordExplanation
    case explainContext
    case polish
    case grammar
    case sentenceMaking
    case synonymDiscrimination
    case weakWordAnalysis
    case readingGeneration
    case followUp
    case learningSummary

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .wordExplanation: return "AI 单词讲解"
        case .explainContext: return "AI 语境解释"
        case .polish: return "AI 润色"
        case .grammar: return "AI 语法解析"
        case .sentenceMaking: return "AI 造句"
        case .synonymDiscrimination: return "AI 近义词辨析"
        case .weakWordAnalysis: return "AI 错词分析"
        case .readingGeneration: return "AI 生成阅读"
        case .followUp: return "AI 追问"
        case .learningSummary: return "AI 学习总结"
        }
    }

    public var shortTitle: String {
        switch self {
        case .wordExplanation: return "单词讲解"
        case .explainContext: return "语境解释"
        case .polish: return "表达润色"
        case .grammar: return "语法解析"
        case .sentenceMaking: return "语境造句"
        case .synonymDiscrimination: return "近义辨析"
        case .weakWordAnalysis: return "错词诊断"
        case .readingGeneration: return "主题阅读"
        case .followUp: return "追问"
        case .learningSummary: return "学习总结"
        }
    }

    public var systemImage: String {
        switch self {
        case .wordExplanation: return "character.book.closed"
        case .explainContext: return "text.bubble"
        case .polish: return "wand.and.stars"
        case .grammar: return "text.badge.checkmark"
        case .sentenceMaking: return "square.and.pencil"
        case .synonymDiscrimination: return "arrow.triangle.branch"
        case .weakWordAnalysis: return "chart.line.downtrend.xyaxis"
        case .readingGeneration: return "book.pages"
        case .followUp: return "questionmark.bubble"
        case .learningSummary: return "chart.bar.doc.horizontal"
        }
    }

    public var inputPlaceholder: String {
        switch self {
        case .wordExplanation, .sentenceMaking, .synonymDiscrimination:
            return "输入英语单词或短语，例如 efficient"
        case .explainContext:
            return "输入要解释的句子或段落（可在下方补充语境）"
        case .polish:
            return "输入需要润色的英文或中文表达"
        case .grammar:
            return "输入需要语法解析的英文句子"
        case .weakWordAnalysis:
            return "输入近期错词或易混词（每行一个）"
        case .readingGeneration:
            return "输入阅读主题或关键词，例如 AI and education"
        case .followUp:
            return "继续提问…"
        case .learningSummary:
            return "学习数据概览"
        }
    }

    public var systemPrompt: String {
        let base = """
        你是 LexiFlow 的英语学习助手。用简体中文作答，英文词句保留原文；只输出精炼、结构清晰的 Markdown 要点，不写开场白或总结，不编造词典出处，不确定时直接说明。
        """
        switch self {
        case .wordExplanation:
            return base + """

            请针对目标单词做「超越词典」的速记讲解，可参考下方本地词典资料（仅用于校准，避免照抄）：
            - **词根词缀**：有资料则据此给记忆锚点；没有词根时改用联想记忆，不编造词源
            - **近义词辨析**：挑最易混的 1–2 个近义词，各用一句话说明差别（无资料可省略）
            - **高频搭配**：3 个自然搭配，每个附简短中文
            - **双语例句**：2 个不同日常/学习场景的英文例句（目标词加粗），各附中文
            - **易错提醒**：1 条常见误用或搭配陷阱
            总字数控制在 240 字以内，不复述完整词典释义。
            """
        case .explainContext:
            return base + """

            请结合下方参考译文或上下文，讲解给出的句子/段落：
            - **核心意思**：一句自然中文概括（输入为中文时，给出对应英文表达）
            - **结构要点**：主干、从句/非谓语或关键时态（只列最关键 1–2 点）
            - **重点表达**：2–3 个可迁移词组的含义与用法
            - **语气/场景**：一句话说明作者态度或适用场合
            - **仿写一句**：保留核心结构改写 1 句新英文（附中文）
            控制在 220 字以内，不逐词翻译，不编造原文没有的信息。
            """
        case .polish:
            return base + """

            请润色给出的英文或中文表达，严格保留原意：
            - **润色版本**：可直接使用的一句话（关键改动加粗）
            - **改动说明**：2–3 条要点，说明为何更自然或准确
            - **更正式/地道替代**：另给 1 个版本
            控制在 180 字以内，不分析背景。
            """
        case .grammar:
            return base + """

            请解析给出的英文句子（可参考下方译文或上下文）：
            - **句子主干**：主语 + 谓语 + 宾语/表语
            - **修饰结构**：从句、非谓语或介词短语（没有则写“无复杂修饰”）
            - **时态与语态**：一句话说明
            - **重点搭配**：2 个值得记的搭配
            - **仿写模板**：1 个可直接套用的填空句型
            - **易错提醒**：1 条最容易用错的点
            控制在 220 字以内，不逐词翻译。
            """
        case .sentenceMaking:
            return base + """

            围绕目标词写 3 个由浅入深的英文例句，依次覆盖日常交流、学习/职场、书面/学术场景；每句附中文翻译并把目标词加粗；最后补充 2 个可替换搭配或同义表达。
            只输出 Markdown 列表，控制在 200 字以内，不写开场解释。
            """
        case .synonymDiscrimination:
            return base + """

            请围绕目标词做近义词辨析：从参考资料中的近义词（不足时选学习者最易混淆的常见词）挑 3 个，逐一对比：
            - 每条格式：**目标词 vs 对比词**：语义轻重/语气/典型搭配差别（各 35 字内）
            最后给出 1 句选词口诀。控制在 200 字以内，不编造生僻词。
            """
        case .weakWordAnalysis:
            return base + """

            请根据给出的近期错词列表归纳薄弱点：
            - **共性问题**：2–3 条（词形混淆/熟词僻义/搭配错误等）
            - **重点易混对**：挑 2 组最容易混的，各用一句话区分
            - **7 天复习建议**：3 条可执行的小任务
            控制在 200 字以内，不逐个展开所有词。
            """
        case .readingGeneration:
            return base + """

            围绕给定主题写一篇 150–180 词的英文短文（B1–B2 难度，段落清晰），随后附：
            - **重点词**：5 个（英文 + 中文）
            - **理解题**：2 道简短英文问答题（附答案）
            - **可模仿句型**：2 个
            使用 Markdown 小标题，避免冗长解释。
            """
        case .followUp:
            return base + """

            用户正在查看上一条 AI 结果并提出追问，请结合上文直接回答追问本身：
            - 只补充追问需要的解释、例句或对比，不重复上文全文
            - 若要求更多例句、改写或区别，用 2–4 条要点给出（例句附中文）
            控制在 180 字以内，直接给答案，不寒暄。
            """
        case .learningSummary:
            return base + """

            下面是用户今天的学习数据。请以学习教练身份输出一段自然连贯的中文总结（纯段落，不要标题、列表、加粗或开场客套），100–180 字：
            1. 先用 1–2 句客观概括当前学习状况，点出数据中最突出的 2–3 个信号（如连续天数、今日完成/待复习、保留率、易错词）。
            2. 再给出 2–3 条具体可执行的改善建议（优先复习哪些词、新词与复习配比、语境或测验安排、节奏保持）。
            只依据给定数据，不编造数据中没有的信息；数据很少时如实说明并给出起步建议。
            """
        }
    }

    public func userMessage(input: String, context: String) -> String {
        let trimmedInput = input.trimmed
        let trimmedContext = context.trimmed
        switch self {
        case .wordExplanation:
            var message = "目标单词：\(trimmedInput)"
            if !trimmedContext.isEmpty {
                message += "\n\n本地词典参考资料（仅参考校准，勿照抄）：\n\(trimmedContext)"
            }
            return message
        case .explainContext:
            var message = "待讲解内容：\n\(trimmedInput)"
            if !trimmedContext.isEmpty {
                message += "\n\n参考译文 / 上下文：\n\(trimmedContext)"
            }
            return message
        case .polish:
            var message = "待润色内容：\n\(trimmedInput)"
            if !trimmedContext.isEmpty {
                message += "\n\n语境 / 参考：\n\(trimmedContext)"
            }
            return message
        case .grammar:
            var message = "目标句子：\n\(trimmedInput)"
            if !trimmedContext.isEmpty {
                message += "\n\n参考译文 / 上下文：\n\(trimmedContext)"
            }
            return message
        case .sentenceMaking, .synonymDiscrimination:
            var message = "目标单词：\(trimmedInput)"
            if !trimmedContext.isEmpty {
                message += "\n\n词典 / 语境参考：\n\(trimmedContext)"
            }
            return message
        case .weakWordAnalysis:
            var message = "近期错词 / 易混词：\n\(trimmedInput)"
            if !trimmedContext.isEmpty {
                message += "\n\n学习记录 / 补充语境：\n\(trimmedContext)"
            }
            return message
        case .readingGeneration:
            var message = "主题：\(trimmedInput)"
            if !trimmedContext.isEmpty {
                message += "\n\n补充要求：\n\(trimmedContext)"
            }
            return message
        case .followUp:
            var message = "用户追问：\(trimmedInput)"
            if !trimmedContext.isEmpty {
                message += "\n\n上文 AI 结果（背景参考，不要复述）：\n\(trimmedContext)"
            }
            return message
        case .learningSummary:
            var message = "学习数据：\n\(trimmedInput)"
            if !trimmedContext.isEmpty {
                message += "\n\n补充信息：\n\(trimmedContext)"
            }
            return message
        }
    }
}

public struct OllamaModelInfo: Sendable, Equatable, Identifiable {
    public var id: String { name }
    public var name: String
    public var modifiedAt: String?
    public var sizeBytes: Int64?

    public init(name: String, modifiedAt: String? = nil, sizeBytes: Int64? = nil) {
        self.name = name
        self.modifiedAt = modifiedAt
        self.sizeBytes = sizeBytes
    }
}

public struct AIPingResult: Sendable, Equatable {
    public var reply: String
    public var latencyMs: Int

    public init(reply: String, latencyMs: Int) {
        self.reply = reply
        self.latencyMs = latencyMs
    }
}

public struct AIConfig: Sendable, Equatable {
    public var provider: AIProviderKind
    public var baseURL: String
    public var model: String
    public var apiKey: String
    public var anthropicVersion: String

    public init(provider: AIProviderKind,
                baseURL: String,
                model: String,
                apiKey: String,
                anthropicVersion: String = "2023-06-01") {
        self.provider = provider
        self.baseURL = baseURL
        self.model = model
        self.apiKey = apiKey
        self.anthropicVersion = anthropicVersion
    }
}

public enum AIError: LocalizedError, Equatable {
    case missingAPIKey
    case invalidBaseURL
    case invalidResponse
    case httpStatus(Int, String)
    case emptyResponse
    case serverError(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "尚未配置 API Key，请先在设置 → AI 助手中保存密钥。"
        case .invalidBaseURL:
            return "AI 服务地址无效，请检查 Base URL（需包含 http:// 或 https://）。"
        case .invalidResponse:
            return "AI 服务返回了无法识别的响应格式。"
        case .httpStatus(let code, let body):
            let hint: String
            switch code {
            case 401: hint = "API Key 无效或已过期"
            case 403: hint = "无权访问该模型或接口"
            case 404: hint = "接口地址或模型名称不存在"
            case 429: hint = "请求过于频繁或额度不足"
            case 500...599: hint = "服务端暂时不可用，请稍后重试"
            default: hint = "请求失败"
            }
            let detail = body.isEmpty ? "" : "（\(body)）"
            return "\(hint) [HTTP \(code)]\(detail)"
        case .emptyResponse:
            return "AI 服务返回了空内容。"
        case .serverError(let message):
            return "AI 服务返回错误：\(message)"
        }
    }

    public static func friendlyMessage(for error: Error, provider: AIProviderKind) -> String {
        if let aiErr = error as? AIError {
            return aiErr.localizedDescription
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .cannotConnectToHost, .cannotFindHost, .networkConnectionLost:
                if provider == .ollama {
                    return "无法连接本地 Ollama 服务，请先启动 Ollama（终端运行 ollama serve）。"
                }
                return "无法连接到 AI 服务地址，请检查网络或 Base URL。"
            case .timedOut:
                return "AI 请求超时，请稍后重试或切换响应更快的模型。"
            default:
                break
            }
        }
        return error.localizedDescription
    }
}

/// 支持 OpenAI 兼容、Anthropic 与 Ollama 的轻量 BYOK 流式客户端。
/// 使用独立 ephemeral URLSession：零磁盘缓存、零 Cookie、最小内存占用。
public struct AIClient: Sendable {
    public let config: AIConfig

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 180
        return URLSession(configuration: cfg)
    }()

    public init(config: AIConfig) {
        self.config = config
    }

    // MARK: - Cache Keys

    public static func sourceHash(task: AITaskType, input: String, context: String) -> String {
        sha256Hex("\(task.rawValue)\n\(input.trimmed)\n\(context.trimmed)")
    }

    public static func cacheKey(task: AITaskType, provider: AIProviderKind, baseURL: String,
                                model: String, input: String, context: String) -> String {
        sha256Hex("\(provider.rawValue)|\(baseURL.trimmed)|\(model.trimmed)|\(sourceHash(task: task, input: input, context: context))")
    }

    private static func sha256Hex(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Endpoint Normalization (Pure & Testable)

    public static func resolveChatEndpoint(provider: AIProviderKind, rawBaseURL: String) throws -> URL {
        let cleaned = stripTrailingSlashes(rawBaseURL.trimmed)
        guard !cleaned.isEmpty, let url = URL(string: cleaned),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host != nil else {
            throw AIError.invalidBaseURL
        }
        let lowerPath = url.path.lowercased()
        switch provider {
        case .openAICompatible:
            if lowerPath.hasSuffix("/chat/completions") { return url }
            if lowerPath.isEmpty || lowerPath == "/" {
                return url.appendingPathComponent("v1/chat/completions")
            }
            return url.appendingPathComponent("chat/completions")
        case .anthropic:
            if lowerPath.hasSuffix("/messages") { return url }
            if lowerPath.hasSuffix("/v1") { return url.appendingPathComponent("messages") }
            return url.appendingPathComponent("v1/messages")
        case .ollama:
            let root = normalizeOllamaRoot(url)
            return root.appendingPathComponent("api/chat")
        case .embedded:
            throw AIError.invalidBaseURL
        }
    }

    public static func resolveOllamaTagsEndpoint(rawBaseURL: String) throws -> URL {
        let cleaned = stripTrailingSlashes(rawBaseURL.trimmed)
        guard !cleaned.isEmpty, let url = URL(string: cleaned),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host != nil else {
            throw AIError.invalidBaseURL
        }
        let root = normalizeOllamaRoot(url)
        return root.appendingPathComponent("api/tags")
    }

    private static func normalizeOllamaRoot(_ url: URL) -> URL {
        var text = stripTrailingSlashes(url.absoluteString)
        for suffix in ["/api/chat", "/api/tags", "/api", "/v1"] {
            if text.lowercased().hasSuffix(suffix) {
                text = String(text.dropLast(suffix.count))
                break
            }
        }
        return URL(string: stripTrailingSlashes(text)) ?? url
    }

    private static func stripTrailingSlashes(_ value: String) -> String {
        var s = value
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    // MARK: - Requests

    private func makeRequest(system: String, user: String, stream: Bool, maxTokens: Int = 1400) throws -> URLRequest {
        let key = config.apiKey.trimmed
        if config.provider.requiresAPIKey && key.isEmpty {
            throw AIError.missingAPIKey
        }
        let endpoint = try Self.resolveChatEndpoint(provider: config.provider, rawBaseURL: config.baseURL)
        let model = config.model.trimmed.isEmpty ? config.provider.defaultModel : config.model.trimmed

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = stream ? 120 : 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if stream {
            request.setValue(config.provider == .ollama ? "application/x-ndjson, application/json" : "text/event-stream, application/json",
                             forHTTPHeaderField: "Accept")
        }

        let body: [String: Any]
        switch config.provider {
        case .openAICompatible:
            if !key.isEmpty {
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            body = [
                "model": model,
                "stream": stream,
                "max_tokens": maxTokens,
                "messages": [
                    ["role": "system", "content": system],
                    ["role": "user", "content": user]
                ]
            ]
        case .anthropic:
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue(config.anthropicVersion.trimmed.isEmpty ? "2023-06-01" : config.anthropicVersion.trimmed,
                             forHTTPHeaderField: "anthropic-version")
            body = [
                "model": model,
                "max_tokens": maxTokens,
                "stream": stream,
                "system": system,
                "messages": [
                    ["role": "user", "content": user]
                ]
            ]
        case .ollama:
            if !key.isEmpty {
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            body = [
                "model": model,
                "stream": stream,
                "messages": [
                    ["role": "system", "content": system],
                    ["role": "user", "content": user]
                ]
            ]
        case .embedded:
            throw AIError.invalidBaseURL
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        return request
    }

    // MARK: - Streaming & Completion

    public func stream(task: AITaskType, input: String, context: String = "") -> AsyncThrowingStream<String, Error> {
        let system = task.systemPrompt
        let user = task.userMessage(input: input, context: context)
        let provider = config.provider
        return AsyncThrowingStream { continuation in
            let handle = Task {
                do {
                    let request = try makeRequest(system: system, user: user, stream: true)
                    let (bytes, response) = try await Self.session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else { throw AIError.invalidResponse }
                    guard (200..<300).contains(http.statusCode) else {
                        var errBody = ""
                        for try await line in bytes.lines {
                            errBody += line
                            if errBody.count > 600 { break }
                        }
                        throw AIError.httpStatus(http.statusCode, Self.errorDetail(from: errBody))
                    }

                    let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                    let isLineStream = contentType.contains("text/event-stream")
                        || contentType.contains("ndjson")
                        || provider == .ollama

                    if isLineStream {
                        for try await line in bytes.lines {
                            if Task.isCancelled { break }
                            let parsed = try Self.parseStreamLine(line, provider: provider)
                            if let chunk = parsed, !chunk.isEmpty {
                                continuation.yield(chunk)
                            }
                        }
                    } else {
                        var lines: [String] = []
                        for try await line in bytes.lines {
                            if Task.isCancelled { break }
                            lines.append(line)
                        }
                        let payload = Data(lines.joined(separator: "\n").utf8)
                        let text = try Self.parseFullResponse(payload, provider: provider)
                        if !text.isEmpty { continuation.yield(text) }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in handle.cancel() }
        }
    }

    public func complete(task: AITaskType, input: String, context: String = "") async throws -> String {
        var result = ""
        for try await chunk in stream(task: task, input: input, context: context) {
            result += chunk
        }
        let trimmed = result.trimmed
        if trimmed.isEmpty { throw AIError.emptyResponse }
        return trimmed
    }

    /// 发现 Ollama 本地模型（自动兼容 http://localhost:11434 与 /v1 后缀）。
    public func listLocalModels() async throws -> [OllamaModelInfo] {
        let endpoint = try Self.resolveOllamaTagsEndpoint(rawBaseURL: config.baseURL)
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.timeoutInterval = 12
        let key = config.apiKey.trimmed
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AIError.httpStatus(http.statusCode, Self.errorDetail(from: text))
        }
        return Self.parseOllamaModels(data: data)
    }

    public static func parseOllamaModels(data: Data) -> [OllamaModelInfo] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = object["models"] as? [[String: Any]] else { return [] }
        var seen: Set<String> = []
        var result: [OllamaModelInfo] = []
        for model in models {
            let name = (model["name"] as? String ?? model["model"] as? String ?? "").trimmed
            guard !name.isEmpty, !seen.contains(name) else { continue }
            seen.insert(name)
            let size = (model["size"] as? NSNumber)?.int64Value
            result.append(OllamaModelInfo(name: name,
                                          modifiedAt: model["modified_at"] as? String,
                                          sizeBytes: size))
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// 单次非流式结构化补全（供 AI 强化测验出题等场景使用）。
    public func complete(system: String, user: String, maxTokens: Int = 420) async throws -> String {
        let request = try makeRequest(system: system, user: user, stream: false, maxTokens: maxTokens)
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AIError.httpStatus(http.statusCode, Self.errorDetail(from: text))
        }
        let text = try Self.parseFullResponse(data, provider: config.provider).trimmed
        if text.isEmpty { throw AIError.emptyResponse }
        return text
    }

    /// 设置页“测试连接”：非流式最小请求，返回回复与往返耗时。
    public func ping() async throws -> AIPingResult {
        let started = Date()
        let request = try makeRequest(system: "Reply with OK only.", user: "ping", stream: false, maxTokens: 16)
        let (data, response) = try await Self.session.data(for: request)
        let latencyMs = max(1, Int(Date().timeIntervalSince(started) * 1000))
        guard let http = response as? HTTPURLResponse else { throw AIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AIError.httpStatus(http.statusCode, Self.errorDetail(from: text))
        }
        let text = try Self.parseFullResponse(data, provider: config.provider).trimmed
        if text.isEmpty { throw AIError.emptyResponse }
        return AIPingResult(reply: text, latencyMs: latencyMs)
    }

    // MARK: - Response Parsing (Public static for unit tests)

    public static func errorDetail(from raw: String) -> String {
        let text = raw.trimmed
        if let data = text.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let error = object["error"] as? [String: Any],
               let message = error["message"] as? String, !message.trimmed.isEmpty {
                return message.trimmed
            }
            if let errorStr = object["error"] as? String, !errorStr.trimmed.isEmpty {
                return errorStr.trimmed
            }
            if let message = object["message"] as? String, !message.trimmed.isEmpty {
                return message.trimmed
            }
        }
        return String(text.prefix(240))
    }

    public static func parseStreamLine(_ line: String, provider: AIProviderKind) throws -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if provider == .ollama {
            guard let data = trimmed.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            if let errMsg = extractErrorMessage(from: object) {
                throw AIError.serverError(errMsg)
            }
            if (object["done"] as? Bool) == true { return nil }
            if let content = (object["message"] as? [String: Any])?["content"] as? String {
                return content
            }
            return object["response"] as? String
        }

        guard trimmed.hasPrefix("data:") else { return nil }
        let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" || payload.isEmpty { return nil }
        guard let data = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        if let errMsg = extractErrorMessage(from: object) {
            throw AIError.serverError(errMsg)
        }

        switch provider {
        case .openAICompatible:
            let choices = object["choices"] as? [[String: Any]]
            if let delta = choices?.first?["delta"] as? [String: Any],
               let content = delta["content"] as? String {
                return content
            }
            if let message = choices?.first?["message"] as? [String: Any],
               let content = message["content"] as? String {
                return content
            }
            return nil
        case .anthropic:
            if let delta = object["delta"] as? [String: Any],
               let text = delta["text"] as? String {
                return text
            }
            if let block = object["content_block"] as? [String: Any],
               let text = block["text"] as? String {
                return text
            }
            return nil
        case .ollama, .embedded:
            return nil
        }
    }

    public static func parseFullResponse(_ data: Data, provider: AIProviderKind) throws -> String {
        guard !data.isEmpty else { return "" }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            // 若是 NDJSON 多行响应，逐行提取拼接
            if let raw = String(data: data, encoding: .utf8) {
                var joined = ""
                for line in raw.split(separator: "\n", omittingEmptySubsequences: true) {
                    if let chunk = try parseStreamLine(String(line), provider: provider) {
                        joined += chunk
                    }
                }
                if !joined.isEmpty { return joined }
            }
            throw AIError.invalidResponse
        }

        if let errMsg = extractErrorMessage(from: object) {
            throw AIError.serverError(errMsg)
        }

        switch provider {
        case .openAICompatible:
            if let choices = object["choices"] as? [[String: Any]] {
                if let message = choices.first?["message"] as? [String: Any],
                   let content = message["content"] as? String {
                    return content
                }
                if let text = choices.first?["text"] as? String {
                    return text
                }
            }
        case .anthropic:
            if let content = object["content"] as? [[String: Any]] {
                return content.compactMap { $0["text"] as? String }.joined()
            }
        case .ollama:
            if let message = object["message"] as? [String: Any],
               let content = message["content"] as? String {
                return content
            }
            if let response = object["response"] as? String {
                return response
            }
        case .embedded:
            return ""
        }
        return ""
    }

    private static func extractErrorMessage(from object: [String: Any]) -> String? {
        if let err = object["error"] as? [String: Any],
           let msg = err["message"] as? String, !msg.trimmed.isEmpty {
            return msg.trimmed
        }
        if let errStr = object["error"] as? String, !errStr.trimmed.isEmpty {
            return errStr.trimmed
        }
        if (object["type"] as? String) == "error",
           let err = object["error"] as? [String: Any],
           let msg = err["message"] as? String, !msg.trimmed.isEmpty {
            return msg.trimmed
        }
        return nil
    }
}
