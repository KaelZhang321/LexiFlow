import Foundation
import SwiftUI
import Translation
import AppKit

public struct TranslationResult: Sendable, Equatable {
    public let text: String
    public let sourceLang: String
    public let targetLang: String
    public let engineID: String
    public let wasCleaned: Bool
    public let cached: Bool

    public init(text: String, sourceLang: String, targetLang: String, engineID: String = "apple", wasCleaned: Bool = false, cached: Bool = false) {
        self.text = text
        self.sourceLang = sourceLang
        self.targetLang = targetLang
        self.engineID = engineID
        self.wasCleaned = wasCleaned
        self.cached = cached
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
    public func cancelAll() {
        let pending = queue
        queue.removeAll()
        active = nil
        lastConfiguration = nil
        configuration = nil
        for item in pending {
            item.continuation.resume(throwing: LexiError.translationCancelled)
        }
    }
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

    public func prepareLanguagePack() async throws {
        ensureHostWindow()
        // prepareTranslation 需要有效 session；通过一次空翻译触发系统下载提示不是可靠路径，
        // 因此这里打开系统翻译设置页，由用户确认下载语言包。
        if let url = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
        throw LexiError.languagePackMissing(LanguagePair(source: "en", target: "zh-Hans"))
    }
}
