import Foundation
import SwiftUI
import Translation
import AppKit
import CryptoKit

public enum TranslationEngineMode: String, Sendable, CaseIterable, Codable, Identifiable {
    case google = "google"
    case baidu = "baidu"
    case local = "local"

    public var id: String { rawValue }

    public var shortTitle: String {
        switch self {
        case .google: return "Google"
        case .baidu: return "Baidu"
        case .local: return "本机"
        }
    }

    public var title: String {
        switch self {
        case .google: return "Google 免费翻译"
        case .baidu: return "百度翻译 API"
        case .local: return "本机离线（Apple + 本地词典）"
        }
    }

    public static func fromStored(_ raw: String) -> TranslationEngineMode {
        switch raw.lowercased() {
        case "google", "auto": return .google
        case "baidu": return .baidu
        case "local", "apple": return .local
        default: return .google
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

    private static let sharedProxySession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.httpMaximumConnectionsPerHost = 4
        if let proxyDict = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [AnyHashable: Any] {
            config.connectionProxyDictionary = proxyDict
        }
        return URLSession(configuration: config)
    }()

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

        let proxySession = sharedProxySession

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

/// 百度翻译开放平台通用文本翻译 API（https://fanyi-api.baidu.com/product/113）。
public enum BaiduTranslationClient {
    public static func mapLanguageCode(_ code: String) -> String {
        let lower = code.lowercased()
        if lower.hasPrefix("zh") { return "zh" }
        if lower.hasPrefix("en") { return "en" }
        return lower.isEmpty ? "auto" : lower
    }

    public static func md5Hex(_ string: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func translate(text: String,
                                 source: String,
                                 target: String,
                                 appID: String,
                                 secretKey: String,
                                 wasCleaned: Bool = false) async throws -> TranslationResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw LexiError.translationFailed(reason: "翻译文本为空")
        }
        let cleanAppID = appID.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSecret = secretKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanAppID.isEmpty, !cleanSecret.isEmpty else {
            throw LexiError.translationFailed(reason: "请在设置中填写百度翻译 APP ID 与密钥")
        }

        let salt = String(Int.random(in: 100000...999999999))
        let sign = md5Hex(cleanAppID + trimmed + salt + cleanSecret)

        var components = URLComponents(string: "https://fanyi-api.baidu.com/api/trans/vip/translate")!
        components.queryItems = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "from", value: mapLanguageCode(source)),
            URLQueryItem(name: "to", value: mapLanguageCode(target)),
            URLQueryItem(name: "appid", value: cleanAppID),
            URLQueryItem(name: "salt", value: salt),
            URLQueryItem(name: "sign", value: sign)
        ]
        guard let url = components.url else {
            throw LexiError.translationFailed(reason: "无法构造百度翻译请求 URL")
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw LexiError.translationFailed(reason: "百度翻译 HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)")
        }
        return try parseResponse(data: data, source: source, target: target, wasCleaned: wasCleaned)
    }

    public static func parseResponse(data: Data,
                                     source: String,
                                     target: String,
                                     wasCleaned: Bool = false) throws -> TranslationResult {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LexiError.translationFailed(reason: "百度翻译返回格式异常")
        }
        if let errCode = root["error_code"] as? String, !errCode.isEmpty {
            let errMsg = (root["error_msg"] as? String) ?? "未知错误"
            throw LexiError.translationFailed(reason: "百度翻译错误 \(errCode)：\(errMsg)")
        }
        guard let list = root["trans_result"] as? [[String: Any]], !list.isEmpty else {
            throw LexiError.translationFailed(reason: "百度翻译结果为空")
        }
        let joined = list.compactMap { $0["dst"] as? String }.joined(separator: "\n")
        guard !joined.isEmpty else {
            throw LexiError.translationFailed(reason: "百度翻译结果为空")
        }
        return TranslationResult(
            text: joined,
            sourceLang: source,
            targetLang: target,
            engineID: "baidu",
            wasCleaned: wasCleaned,
            cached: false
        )
    }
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
    public var preferredEngine: TranslationEngineMode = .google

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
        case .baidu, .local:
            return try await translateWithApple(text: text, source: source, target: target, wasCleaned: wasCleaned)
        }
    }

    public func translateLocal(text: String, source: String, target: String, wasCleaned: Bool = false) async throws -> TranslationResult {
        try await translateWithApple(text: text, source: source, target: target, wasCleaned: wasCleaned)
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
