import Foundation
import SwiftUI
import Translation
import AppKit

public enum TranslationEngineMode: String, Sendable, CaseIterable, Codable {
    case auto = "auto"
    case google = "google"
    case apple = "apple"

    public var title: String {
        switch self {
        case .auto: return "智能（Google 免费优先，离线回退本地）"
        case .google: return "Google 免费翻译"
        case .apple: return "仅本地离线翻译（Apple）"
        }
    }
}

public struct TranslationResult: Sendable, Equatable {
    public let text: String
    public let sourceLang: String
    public let targetLang: String
    public let engineID: String
    public let wasCleaned: Bool
    public let cached: Bool
    /// Google 免费翻译返回的附加词典备选释义（如按词性分组的同义译文）
    public let alternatives: [String]
    /// Google 返回的音标/拼音（dt=rm）
    public let phonetic: String?
    /// Google 返回的英文权威定义（dt=md）
    public let googleDefinitions: [String]
    /// Google 返回的同义词（dt=ss）
    public let googleSynonyms: [String]
    /// Google 返回的官方例句（dt=ex）
    public let googleExamples: [String]
    /// 若回退到本地翻译，记录 Google 失败原因便于排查
    public let fallbackReason: String?

    public init(text: String,
                sourceLang: String,
                targetLang: String,
                engineID: String = "apple",
                wasCleaned: Bool = false,
                cached: Bool = false,
                alternatives: [String] = [],
                phonetic: String? = nil,
                googleDefinitions: [String] = [],
                googleSynonyms: [String] = [],
                googleExamples: [String] = [],
                fallbackReason: String? = nil) {
        self.text = text
        self.sourceLang = sourceLang
        self.targetLang = targetLang
        self.engineID = engineID
        self.wasCleaned = wasCleaned
        self.cached = cached
        self.alternatives = alternatives
        self.phonetic = phonetic
        self.googleDefinitions = googleDefinitions
        self.googleSynonyms = googleSynonyms
        self.googleExamples = googleExamples
        self.fallbackReason = fallbackReason
    }
}

/// 免费 Google 翻译接口客户端（translate.googleapis.com，无需 API Key）。
public enum GoogleFreeTranslationClient {
    public static func mapLanguageCode(_ code: String) -> String {
        let lower = code.lowercased()
        if lower.hasPrefix("zh") { return "zh-CN" }
        if lower.hasPrefix("en") { return "en" }
        return lower.isEmpty ? "auto" : lower
    }

    public static func translate(text: String,
                                 source: String,
                                 target: String,
                                 wasCleaned: Bool = false,
                                 session: URLSession = .shared) async throws -> TranslationResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw LexiError.translationFailed(reason: "翻译文本为空")
        }

        let sl = mapLanguageCode(source)
        let tl = mapLanguageCode(target)
        let endpoints: [(host: String, client: String)] = [
            ("translate.googleapis.com", "dict-chrome-ex"),
            ("translate.googleapis.com", "gtx"),
            ("clients5.google.com", "dict-chrome-ex"),
            ("translate.googleapis.com", "at"),
            ("translate.google.com", "gtx")
        ]

        // 使用最新系统代理配置（兼容 Clash 等本地代理）
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        if let proxyDict = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [AnyHashable: Any] {
            config.connectionProxyDictionary = proxyDict
        }
        let proxySession = URLSession(configuration: config)
        defer { proxySession.finishTasksAndInvalidate() }

        let chromeUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
        var lastError: Error = LexiError.translationFailed(reason: "Google 翻译服务暂不可用")
        for ep in endpoints {
            var components = URLComponents()
            components.scheme = "https"
            components.host = ep.host
            components.path = "/translate_a/single"
            components.queryItems = [
                URLQueryItem(name: "client", value: ep.client),
                URLQueryItem(name: "hl", value: "en"),
                URLQueryItem(name: "sl", value: sl),
                URLQueryItem(name: "tl", value: tl),
                URLQueryItem(name: "dt", value: "t"),
                URLQueryItem(name: "dt", value: "bd"),
                URLQueryItem(name: "dt", value: "md"),
                URLQueryItem(name: "dt", value: "ss"),
                URLQueryItem(name: "dt", value: "ex"),
                URLQueryItem(name: "dt", value: "rm"),
                URLQueryItem(name: "q", value: trimmed)
            ]
            guard let url = components.url else { continue }
            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            request.setValue(chromeUA, forHTTPHeaderField: "User-Agent")
            request.setValue("en-US,en;q=0.9,zh-CN;q=0.8", forHTTPHeaderField: "Accept-Language")
            do {
                let (data, response) = try await proxySession.data(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    lastError = LexiError.translationFailed(reason: "HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)")
                    continue
                }
                return try parseResponse(data: data, source: source, target: target, wasCleaned: wasCleaned)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    public static func parseResponse(data: Data,
                                     source: String,
                                     target: String,
                                     wasCleaned: Bool = false) throws -> TranslationResult {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else {
            throw LexiError.translationFailed(reason: "Google 翻译返回格式异常")
        }

        var translatedParts: [String] = []
        var phonetic: String? = nil
        for seg in segments {
            guard let arr = seg as? [Any] else { continue }
            if let piece = arr.first as? String, !piece.isEmpty {
                translatedParts.append(piece)
            } else if arr.count >= 4, let srcPhonetic = arr[3] as? String, !srcPhonetic.isEmpty {
                phonetic = srcPhonetic
            } else if arr.count >= 3, let tgtPhonetic = arr[2] as? String, !tgtPhonetic.isEmpty, phonetic == nil {
                phonetic = tgtPhonetic
            }
        }
        let mainText = translatedParts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !mainText.isEmpty else {
            throw LexiError.translationFailed(reason: "Google 翻译结果为空")
        }

        // 1. 词典备选释义（root[1]）
        var alternatives: [String] = []
        if root.count > 1, let dictGroups = root[1] as? [Any] {
            for group in dictGroups {
                guard let arr = group as? [Any],
                      let pos = arr.first as? String,
                      arr.count > 1,
                      let terms = arr[1] as? [String],
                      !terms.isEmpty else { continue }
                let preview = terms.prefix(6).joined(separator: "、")
                alternatives.append("\(pos): \(preview)")
            }
        }

        // 2. 同义词（root[11], dt=ss）
        var googleSynonyms: [String] = []
        var seenSyn = Set<String>()
        if root.count > 11, let synGroups = root[11] as? [Any] {
            for group in synGroups {
                guard let arr = group as? [Any], arr.count > 1, let clusters = arr[1] as? [Any] else { continue }
                for cluster in clusters {
                    guard let cArr = cluster as? [Any], let words = cArr.first as? [String] else { continue }
                    for w in words {
                        let cleaned = w.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleaned.isEmpty, seenSyn.insert(cleaned.lowercased()).inserted {
                            googleSynonyms.append(cleaned)
                            if googleSynonyms.count >= 15 { break }
                        }
                    }
                    if googleSynonyms.count >= 15 { break }
                }
                if googleSynonyms.count >= 15 { break }
            }
        }

        // 3. 英文权威定义（root[12], dt=md）
        var googleDefinitions: [String] = []
        if root.count > 12, let defGroups = root[12] as? [Any] {
            for group in defGroups {
                guard let arr = group as? [Any],
                      let pos = arr.first as? String,
                      arr.count > 1,
                      let defs = arr[1] as? [Any] else { continue }
                for d in defs.prefix(3) {
                    guard let dArr = d as? [Any], let gloss = dArr.first as? String, !gloss.isEmpty else { continue }
                    googleDefinitions.append("[\(pos)] \(gloss)")
                }
            }
        }

        // 4. 官方例句（root[13], dt=ex）
        var googleExamples: [String] = []
        if root.count > 13, let exRoot = root[13] as? [Any], let exList = exRoot.first as? [Any] {
            for item in exList.prefix(6) {
                guard let arr = item as? [Any], let raw = arr.first as? String, !raw.isEmpty else { continue }
                let clean = raw
                    .replacingOccurrences(of: "<b>", with: "")
                    .replacingOccurrences(of: "</b>", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    googleExamples.append(clean)
                }
            }
        }

        return TranslationResult(
            text: mainText,
            sourceLang: source,
            targetLang: target,
            engineID: "google-free",
            wasCleaned: wasCleaned,
            cached: false,
            alternatives: alternatives,
            phonetic: phonetic,
            googleDefinitions: googleDefinitions,
            googleSynonyms: googleSynonyms,
            googleExamples: googleExamples
        )
    }
}

public enum TranslationAvailability: Sendable, Equatable {
    case installed
    case needsDownload
    case unsupported
}

/// 串行队列 + 续体桥接 SwiftUI `.translationTask`。每个请求只 resume 一次。
@MainActor
public final class TranslationBridge: ObservableObject {
    @Published public var configuration: TranslationSession.Configuration?

    private struct Pending {
        let id: UUID
        let text: String
        let source: String
        let target: String
        let continuation: CheckedContinuation<TranslationResult, Error>
    }

    private var queue: [Pending] = []
    private var active: Pending?
    private var lastConfiguration: TranslationSession.Configuration?

    public init() {}

    public func enqueue(text: String, source: String, target: String) async throws -> TranslationResult {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<TranslationResult, Error>) in
            queue.append(Pending(id: UUID(), text: text, source: source, target: target, continuation: continuation))
            pump()
        }
    }

    private func pump() {
        guard active == nil, let next = queue.first else { return }
        active = next
        let sourceLanguage = Locale.Language(identifier: next.source)
        let targetLanguage = Locale.Language(identifier: next.target)
        if var existing = lastConfiguration,
           existing.source == sourceLanguage,
           existing.target == targetLanguage {
            existing.invalidate()
            lastConfiguration = existing
            configuration = existing
        } else {
            let config = TranslationSession.Configuration(source: sourceLanguage, target: targetLanguage)
            lastConfiguration = config
            configuration = config
        }
    }

    /// 由 `.translationTask` 回调调用。完成/失败后都清除 active 并继续队列。
    public func run(session: TranslationSession) async {
        guard let current = active else { return }
        do {
            let response = try await session.translate(current.text)
            active = nil
            queue.removeFirst()
            current.continuation.resume(returning: TranslationResult(
                text: response.targetText,
                sourceLang: current.source,
                targetLang: current.target,
                engineID: "apple",
                wasCleaned: false,
                cached: false
            ))
        } catch {
            active = nil
            queue.removeFirst()
            current.continuation.resume(throwing: LexiError.translationFailed(reason: error.localizedDescription))
        }
        pump()
    }

    /// 取消所有在途请求（应用退出/用户取消）。
}

/// 常驻隐藏宿主视图，保持 `.translationTask` 生命周期。
public struct TranslationHostView: View {
    @ObservedObject public var bridge: TranslationBridge

    public init(bridge: TranslationBridge) {
        self.bridge = bridge
    }

    public var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .translationTask(bridge.configuration) { session in
                await bridge.run(session: session)
            }
    }
}

@MainActor
public final class AppleTranslationService {
    private let bridge = TranslationBridge()
    private var hostWindow: NSWindow?
    public var preferredEngine: TranslationEngineMode = .auto

    public init() {}

    private func ensureHostWindow() {
        if hostWindow != nil { return }
        let host = NSHostingView(rootView: TranslationHostView(bridge: bridge))
        let window = NSWindow(
            contentRect: NSRect(x: -3000, y: -3000, width: 2, height: 1),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = host
        window.isOpaque = false
        window.backgroundColor = .clear
        window.alphaValue = 0.01
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        window.orderBack(nil)
        hostWindow = window
    }

    public func availability(from source: String, to target: String) async -> TranslationAvailability {
        let status = await LanguageAvailability().status(
            from: Locale.Language(identifier: source),
            to: Locale.Language(identifier: target)
        )
        switch status {
        case .installed: return .installed
        case .supported: return .needsDownload
        case .unsupported: return .unsupported
        @unknown default: return .unsupported
        }
    }

    public func translate(text: String, source: String, target: String, wasCleaned: Bool = false) async throws -> TranslationResult {
        switch preferredEngine {
        case .google:
            return try await GoogleFreeTranslationClient.translate(
                text: text, source: source, target: target, wasCleaned: wasCleaned
            )
        case .auto:
            do {
                return try await GoogleFreeTranslationClient.translate(
                    text: text, source: source, target: target, wasCleaned: wasCleaned
                )
            } catch {
                NSLog("[LexiFlow] GoogleFreeTranslationClient failed, falling back to Apple: %@", error.localizedDescription)
                let fallback = try await translateWithApple(text: text, source: source, target: target, wasCleaned: wasCleaned)
                return TranslationResult(
                    text: fallback.text,
                    sourceLang: fallback.sourceLang,
                    targetLang: fallback.targetLang,
                    engineID: fallback.engineID,
                    wasCleaned: fallback.wasCleaned,
                    cached: fallback.cached,
                    fallbackReason: error.localizedDescription
                )
            }
        case .apple:
            return try await translateWithApple(text: text, source: source, target: target, wasCleaned: wasCleaned)
        }
    }

    private func translateWithApple(text: String, source: String, target: String, wasCleaned: Bool) async throws -> TranslationResult {
        let state = await availability(from: source, to: target)
        let pair = LanguagePair(source: source, target: target)
        switch state {
        case .installed:
            break
        case .needsDownload:
            throw LexiError.languagePackMissing(pair)
        case .unsupported:
            throw LexiError.unsupportedLanguagePair(pair)
        }
        ensureHostWindow()
        var result = try await bridge.enqueue(text: text, source: source, target: target)
        result = TranslationResult(
            text: result.text,
            sourceLang: result.sourceLang,
            targetLang: result.targetLang,
            engineID: result.engineID,
            wasCleaned: wasCleaned,
            cached: result.cached
        )
        return result
    }

}
