import Foundation
import CryptoKit

/// AI 提供商（BYOK：用户自带密钥）。
public enum AIProviderKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case openAICompatible = "openai"
    case anthropic = "anthropic"
    case ollama = "ollama"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .openAICompatible: return "OpenAI 兼容"
        case .anthropic: return "Anthropic"
        case .ollama: return "Ollama（本地）"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .openAICompatible: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com"
        case .ollama: return "http://localhost:11434"
        }
    }

    public var defaultModel: String {
        switch self {
        case .openAICompatible: return "gpt-4o-mini"
        case .anthropic: return "claude-3-5-haiku-latest"
        case .ollama: return "llama3.2"
        }
    }

    public var requiresAPIKey: Bool {
        self != .ollama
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
        }
    }

    public var inputPlaceholder: String {
        switch self {
        case .wordExplanation, .sentenceMaking, .synonymDiscrimination: return "输入英语单词或短语，例如 abandon"
        case .explainContext: return "输入要解释的句子或段落（可在下方补充上下文）"
        case .polish: return "输入需要润色的英文或中文表达"
        case .grammar: return "输入需要语法解析的英文句子"
        case .weakWordAnalysis: return "输入近期错词 / 复习记录（每行一个词或一条记录）"
        case .readingGeneration: return "输入阅读主题或关键词，例如 AI and education"
        }
    }

    public var systemPrompt: String {
        let base = "你是 LexiFlow 的英语学习助手。请使用简体中文解释，必要时保留英文原词；输出结构清晰的 Markdown，避免冗长寒暄。不要编造词典来源或引用；不确定时明确说明。"
        switch self {
        case .wordExplanation:
            return base + "\n任务：讲解给定单词。必须包含：1) 核心释义与常见词性；2) 词根词缀与构词记忆；3) 近义词与反义词（各列 3-5 个并区分用法）；4) 常见搭配；5) 两个地道双语例句；6) 易错点或记忆技巧。"
        case .explainContext:
            return base + "\n任务：结合给定上下文解释输入内容的含义，分析语法结构、关键搭配与地道用法，并给出一个可迁移例句。"
        case .polish:
            return base + "\n任务：润色输入表达。先给出“润色版”，再列出关键修改及理由，最后给出更地道/正式的替代表达。保持原意，不添加原文没有的信息。"
        case .grammar:
            return base + "\n任务：解析句子的语法：主干、句子成分、时态语态、从句/非谓语、关键搭配；最后用一句话说明如何仿写。"
        case .sentenceMaking:
            return base + "\n任务：围绕输入单词或结构，写出 3 个由易到难、语境不同的英文例句，每句附中文翻译，并标注一个可替换表达。"
        case .synonymDiscrimination:
            return base + "\n任务：对输入单词及其常见近义词做辨析：列出每个词的核心含义、语气强弱、典型搭配、一个例句，并给出选择建议。"
        case .weakWordAnalysis:
            return base + "\n任务：根据提供的复习/错词记录，归纳 3-5 个最可能的学习薄弱点，分析错误模式，并给出接下来 7 天的可执行复习计划。"
        case .readingGeneration:
            return base + "\n任务：围绕主题生成一篇约 180-240 词的英文短文（CEFR B1-B2），随后列出 6 个带中文释义的重点词汇、2 个理解题（附答案），并说明可以重点学习的 2 个句型。"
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

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey: return "尚未配置 API Key，请先在设置 → AI 助手中保存密钥。"
        case .invalidBaseURL: return "AI 服务地址无效，请在设置中检查 Base URL。"
        case .invalidResponse: return "AI 服务返回了无法识别的响应。"
        case .httpStatus(let code, let body):
            let detail = body.isEmpty ? "" : "：\(body)"
            return "AI 服务请求失败（HTTP \(code)）\(detail)"
        case .emptyResponse: return "AI 服务返回了空内容。"
        }
    }
}

/// 支持 OpenAI 兼容、Anthropic 与 Ollama 的 BYOK 流式客户端。
public struct AIClient: Sendable {
    public let config: AIConfig

    public init(config: AIConfig) {
        self.config = config
    }

    // MARK: Cache keys

    public static func sourceHash(task: AITaskType, input: String, context: String) -> String {
        sha256Hex("\(task.rawValue)\n\(input.trimmed)\n\(context.trimmed)")
    }

    public static func cacheKey(task: AITaskType, provider: AIProviderKind, baseURL: String,
                                model: String, input: String, context: String) -> String {
        sha256Hex("\(provider.rawValue)|\(baseURL.trimmed)|\(model.trimmed)|\(sourceHash(task: task, input: input, context: context))")
    }

    public var cacheKeyForCurrentTask: (AITaskType, String, String) -> String {
        { task, input, context in
            Self.cacheKey(task: task, provider: config.provider, baseURL: config.baseURL,
                          model: config.model, input: input, context: context)
        }
    }

    private static func sha256Hex(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Requests

    private func makeRequest(system: String, user: String, maxTokens: Int = 1400) throws -> URLRequest {
        let key = config.apiKey.trimmed
        if config.provider.requiresAPIKey && key.isEmpty {
            throw AIError.missingAPIKey
        }
        let trimmedBase = config.baseURL.trimmed
        let rawBase = trimmedBase.hasSuffix("/") ? String(trimmedBase.dropLast()) : trimmedBase
        guard !rawBase.isEmpty, let base = URL(string: rawBase) else {
            throw AIError.invalidBaseURL
        }

        let endpoint: URL
        switch config.provider {
        case .openAICompatible:
            endpoint = base.appendingPathComponent("chat/completions")
        case .anthropic:
            if rawBase.hasSuffix("/v1") {
                endpoint = base.appendingPathComponent("messages")
            } else {
                endpoint = base.appendingPathComponent("v1/messages")
            }
        case .ollama:
            endpoint = base.appendingPathComponent("api/chat")
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var body: [String: Any] = [:]
        switch config.provider {
        case .openAICompatible:
            if !key.isEmpty {
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            body = [
                "model": config.model.trimmed,
                "stream": true,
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
                "model": config.model.trimmed,
                "max_tokens": maxTokens,
                "stream": true,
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
                "model": config.model.trimmed,
                "stream": true,
                "messages": [
                    ["role": "system", "content": system],
                    ["role": "user", "content": user]
                ]
            ]
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        return request
    }

    // MARK: Public API

    public func stream(task: AITaskType, input: String, context: String = "") -> AsyncThrowingStream<String, Error> {
        let system = task.systemPrompt
        let user = task.userMessage(input: input, context: context)
        let provider = config.provider
        return AsyncThrowingStream { continuation in
            let handle = Task {
                do {
                    let request = try makeRequest(system: system, user: user)
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else { throw AIError.invalidResponse }
                    guard (200..<300).contains(http.statusCode) else {
                        var body = ""
                        for try await line in bytes.lines {
                            body += line
                            if body.count > 600 { break }
                        }
                        throw AIError.httpStatus(http.statusCode, Self.errorDetail(from: body))
                    }
                    let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                    if contentType.contains("text/event-stream") {
                        for try await line in bytes.lines {
                            if Task.isCancelled { break }
                            guard let chunk = Self.parseSSELine(line, provider: provider), !chunk.isEmpty else { continue }
                            continuation.yield(chunk)
                        }
                    } else {
                        var data = Data()
                        for try await byte in bytes {
                            if Task.isCancelled { break }
                            data.append(byte)
                        }
                        let text = Self.parseFullResponse(data, provider: provider)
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

    /// 发现 Ollama 本地模型（GET {baseURL}/api/tags）。
    public func listLocalModels() async throws -> [OllamaModelInfo] {
        let trimmedBase = config.baseURL.trimmed
        let rawBase = trimmedBase.hasSuffix("/") ? String(trimmedBase.dropLast()) : trimmedBase
        guard !rawBase.isEmpty, let base = URL(string: rawBase) else {
            throw AIError.invalidBaseURL
        }
        let endpoint = base.appendingPathComponent("api/tags")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        let key = config.apiKey.trimmed
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AIError.httpStatus(http.statusCode, Self.errorDetail(from: text))
        }
        return Self.parseOllamaModels(data: data)
    }

    /// 解析 Ollama /api/tags 响应；独立出来便于单元测试。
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

    /// 设置页“测试连接”：发送极小的请求验证地址、密钥与模型。
    public func ping() async throws -> String {
        let request = try makeRequest(system: "You are a connection test. Reply with OK only.", user: "ping", maxTokens: 16)
        // ping 不需要流式：构建非流式请求体以兼容只返回 JSON 的服务。
        var plain = request
        if let body = request.httpBody,
           var object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
            object["stream"] = false
            plain.httpBody = try? JSONSerialization.data(withJSONObject: object, options: [])
        }
        let (data, response) = try await URLSession.shared.data(for: plain)
        guard let http = response as? HTTPURLResponse else { throw AIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AIError.httpStatus(http.statusCode, Self.errorDetail(from: text))
        }
        let text = Self.parseFullResponse(data, provider: config.provider).trimmed
        if text.isEmpty { throw AIError.emptyResponse }
        return text
    }

    // MARK: Response parsing

    private static func errorDetail(from raw: String) -> String {
        let text = raw.trimmed
        if let data = text.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let error = object["error"] as? [String: Any],
           let message = error["message"] as? String {
            return message
        }
        return String(text.prefix(240))
    }

    private static func parseSSELine(_ line: String, provider: AIProviderKind) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if provider == .ollama {
            guard let data = trimmed.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let done = object["done"] as? Bool ?? false
            if done { return nil }
            return (object["message"] as? [String: Any])?["content"] as? String
        }
        guard trimmed.hasPrefix("data:") else { return nil }
        let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" { return nil }
        guard let data = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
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
        case .ollama:
            return nil
        }
    }

    private static func parseFullResponse(_ data: Data, provider: AIProviderKind) -> String {
        guard !data.isEmpty else { return "" }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(data: data, encoding: .utf8) ?? ""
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
        }
        if let error = object["error"] as? [String: Any],
           let message = error["message"] as? String {
            return message
        }
        return ""
    }
}
