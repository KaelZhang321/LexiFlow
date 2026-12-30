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

    public init(text: String,
                sourceLang: String,
                targetLang: String,
                engineID: String = "apple",
                wasCleaned: Bool = false,
                cached: Bool = false,
                alternatives: [String] = []) {
        self.text = text
        self.sourceLang = sourceLang
        self.targetLang = targetLang
        self.engineID = engineID
        self.wasCleaned = wasCleaned
        self.cached = cached
        self.alternatives = alternatives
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
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: sl),
            URLQueryItem(name: "tl", value: tl),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "dt", value: "bd"),
            URLQueryItem(name: "q", value: trimmed)
        ]
        guard let url = components.url else {
            throw LexiError.translationFailed(reason: "无法构造 Google 翻译请求 URL")
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw LexiError.translationFailed(reason: "Google 翻译服务暂不可用")
        }
        return try parseResponse(data: data, source: source, target: target, wasCleaned: wasCleaned)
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
        for seg in segments {
            if let arr = seg as? [Any], let piece = arr.first as? String, !piece.isEmpty {
                translatedParts.append(piece)
            }
        }
        let mainText = translatedParts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !mainText.isEmpty else {
            throw LexiError.translationFailed(reason: "Google 翻译结果为空")
        }

        // 解析可选词典备选数据（root[1]）
        var alternatives: [String] = []
        if root.count > 1, let dictGroups = root[1] as? [Any] {
            for group in dictGroups {
                guard let arr = group as? [Any],
                      let pos = arr.first as? String,
                      arr.count > 1,
                      let terms = arr[1] as? [String],
                      !terms.isEmpty else { continue }
                let preview = terms.prefix(4).joined(separator: "、")
                alternatives.append("\(pos): \(preview)")
            }
        }

        return TranslationResult(
            text: mainText,
            sourceLang: source,
            targetLang: target,
            engineID: "google-free",
            wasCleaned: wasCleaned,
            cached: false,
            alternatives: alternatives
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
            if let googleResult = try? await GoogleFreeTranslationClient.translate(
                text: text, source: source, target: target, wasCleaned: wasCleaned
            ) {
                return googleResult
            }
            // 断网或请求异常时自动回退 Apple 本地离线翻译
            return try await translateWithApple(text: text, source: source, target: target, wasCleaned: wasCleaned)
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
