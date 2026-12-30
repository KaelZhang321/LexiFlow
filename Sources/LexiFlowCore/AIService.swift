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
        }
    }

    public var systemPrompt: String {
        let base = """
        你是 LexiFlow 的英语学习助手。请用简体中文作答（英文词句保留原文），输出精炼、结构清晰的 Markdown，直接切入主题，不要客套寒暄。不编造词典出处；不确定时直接说明。
        """
        switch self {
        case .wordExplanation:
            return base + """
            \n请按以下结构讲解单词：
            **核心释义**：常见词性与精准中文含义
            **构词记忆**：词根词缀拆分与记忆锚点
            **近义词与反义词**：各列 2–4 个并点明核心差异
            **高频搭配**：3–5 个地道搭配
            **双语例句**：2 句真实语境例句（附中文）
            **易错提醒**：1 条常见误区或搭配陷阱
            """
        case .explainContext:
            return base + "\n结合上下文解释输入内容的准确含义、隐含语气、关键搭配与句式亮点，并给出 1 个可迁移例句。"
        case .polish:
            return base + "\n先给出**润色版本**，再以要点说明 2–4 处关键改动原因，最后提供 1 个更正式或更地道的替代表达。严格保留原意。"
        case .grammar:
            return base + "\n拆解句子主干、从句/非谓语结构、时态语态与关键词组，最后给出 1 句可直接套用的仿写模板。"
        case .sentenceMaking:
            return base + "\n围绕输入词/结构写出 3 个由浅入深、场景不同的地道英文例句（日常/职场/学术），每句附中文翻译与 1 个可替换表达。"
        case .synonymDiscrimination:
            return base + "\n对比输入词与 3–4 个核心近义词：分别说明语义侧重、语气强弱、典型搭配与 1 条例句，最后给出一句话选词口诀。"
        case .weakWordAnalysis:
            return base + "\n归纳这些易错词的 3 个共性薄弱点（词形混淆/熟词僻义/搭配错误等），并给出 7 天可执行复习建议。"
        case .readingGeneration:
            return base + "\n围绕主题写一篇 180–230 词的英文短文（B1–B2），随后列出 6 个带中文释义的重点词、2 道理解题（附简答）与 2 个可模仿句型。"
        case .followUp:
            return base + "\n请基于下方给出的上文结果，简洁直接回答用户的追问；涉及英语词汇或例句时给出清晰要点与必要示例。"
        }
    }

    public func userMessage(input: String, context: String) -> String {
        let trimmedInput = input.trimmed
        let trimmedContext = context.trimmed
        var message = "输入：\n\(trimmedInput)"
        if !trimmedContext.isEmpty {
            message += "\n\n上下文 / 参考资料：\n\(trimmedContext)"
        }
        return message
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
